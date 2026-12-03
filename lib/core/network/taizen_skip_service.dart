import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import 'package:aniways/core/logger.dart';
import 'package:aniways/core/network/extractor_service.dart';
import 'package:aniways/core/network/network_utils.dart';

class EpisodeSkipTimes {
  const EpisodeSkipTimes({
    this.intro,
    this.outro,
    this.recap,
  });

  final TimeRange? intro;
  final TimeRange? outro;
  final TimeRange? recap;

  bool get isEmpty => intro == null && outro == null && recap == null;

  Map<String, dynamic> toJson() => {
    if (intro != null) 'intro': {'start': intro!.start, 'end': intro!.end},
    if (outro != null) 'outro': {'start': outro!.start, 'end': outro!.end},
    if (recap != null) 'recap': {'start': recap!.start, 'end': recap!.end},
  };

  static EpisodeSkipTimes? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final intro = TimeRange.fromJson(raw['intro']);
    final outro = TimeRange.fromJson(raw['outro']);
    final recap = TimeRange.fromJson(raw['recap']);
    final st = EpisodeSkipTimes(intro: intro, outro: outro, recap: recap);
    return st.isEmpty ? null : st;
  }
}

class TaizenEpisodeData {
  const TaizenEpisodeData({
    this.title,
    this.image,
    this.overview,
    this.airDateIso,
    this.durationSeconds,
    this.skipTimes,
  });

  final String? title;
  final String? image;
  final String? overview;
  final String? airDateIso;
  final int? durationSeconds;
  final EpisodeSkipTimes? skipTimes;

  Map<String, dynamic> toJson() => {
    if (title != null) 'title': title,
    if (image != null) 'image': image,
    if (overview != null) 'overview': overview,
    if (airDateIso != null) 'airDateIso': airDateIso,
    if (durationSeconds != null) 'durationSeconds': durationSeconds,
    if (skipTimes != null) 'skipTimes': skipTimes!.toJson(),
  };

  factory TaizenEpisodeData.fromJson(Map<String, dynamic> json) {
    return TaizenEpisodeData(
      title: json['title'] as String?,
      image: json['image'] as String?,
      overview: json['overview'] as String?,
      airDateIso: json['airDateIso'] as String?,
      durationSeconds: (json['durationSeconds'] as num?)?.toInt(),
      skipTimes: EpisodeSkipTimes.fromJson(json['skipTimes']),
    );
  }
}

/// Fetches and caches episode metadata and skip timestamps (`OP`, `ED`,
/// `MIXED_OP`, `MIXED_ED`, `RECAP`) from Taizen's GraphQL API in 50-episode
/// pages, backed by both memory and disk cache with airing-aware TTLs.
class TaizenSkipService {
  TaizenSkipService._();

  static final TaizenSkipService instance = TaizenSkipService._();

  static const String _endpoint = 'https://taizen.moe/api/graphql';
  static const int _pageSize = 50;
  static const Duration _completedTtl = Duration(days: 14);
  static const Duration _airingFallbackTtl = Duration(hours: 6);
  static const Duration _maxAiringTtl = Duration(days: 7);

  static const String _query = r'''
    query ($id: Int!, $page: Int!, $perPage: Int!) {
      anime(id: $id) {
        episodeList(page: $page, perPage: $perPage) {
          number
          isSpecial
          title {
            english
            romaji
          }
          airingAt
          runtime
          overview
          image
          skipTimes {
            type
            startTime
            endTime
            episodeLength
          }
        }
      }
    }
  ''';

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 8),
      headers: const {'Content-Type': 'application/json'},
    ),
  );

  // Cache key: "<anilistId>_<page>" -> { episodeNumber: TaizenEpisodeData }
  final Map<String, Map<int, TaizenEpisodeData>> _pageCache = {};
  final Map<String, Future<Map<int, TaizenEpisodeData>>> _inFlight = {};
  DateTime? _cooldownUntil;
  Directory? _cacheDir;

  int _pageForEpisode(int episodeNumber) =>
      ((episodeNumber - 1) ~/ _pageSize) + 1;

  Future<Directory?> _getCacheDir() async {
    if (_cacheDir != null) return _cacheDir;
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory('${support.path}/taizen_cache');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _cacheDir = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  /// Returns cached skip times synchronously if that 50-episode page is in memory.
  EpisodeSkipTimes? getCached(int anilistId, int episodeNumber) {
    return getCachedEpisode(anilistId, episodeNumber)?.skipTimes;
  }

  /// Returns cached episode metadata + skip times synchronously if in memory.
  TaizenEpisodeData? getCachedEpisode(int anilistId, int episodeNumber) {
    if (anilistId <= 0 || episodeNumber <= 0) return null;
    final page = _pageForEpisode(episodeNumber);
    return _pageCache['${anilistId}_$page']?[episodeNumber];
  }

  /// Returns `true` if every episode number in [episodeNumbers] already has its
  /// 50-episode Taizen page in memory.
  bool arePagesCached(int anilistId, Iterable<int> episodeNumbers) {
    if (anilistId <= 0) return true;
    for (final ep in episodeNumbers) {
      if (ep <= 0) continue;
      final key = '${anilistId}_${_pageForEpisode(ep)}';
      if (!_pageCache.containsKey(key)) return false;
    }
    return true;
  }

  /// Prefetches all uncached 50-episode pages covering [episodeNumbers]
  /// (checking disk cache first, then network if missing or expired).
  /// Returns `true` if any page was newly populated.
  Future<bool> fetchPagesForEpisodes(
    int anilistId,
    Iterable<int> episodeNumbers, {
    bool isCompleted = false,
    int? nextAiringAtSec,
  }) async {
    if (anilistId <= 0) return false;

    final pagesToCheck = <int, int>{};
    for (final ep in episodeNumbers) {
      if (ep <= 0) continue;
      final page = _pageForEpisode(ep);
      final key = '${anilistId}_$page';
      if (!_pageCache.containsKey(key)) {
        pagesToCheck.putIfAbsent(page, () => ep);
      }
    }
    if (pagesToCheck.isEmpty) return false;

    final results = await Future.wait(
      pagesToCheck.entries.map(
        (e) => _loadPage(
          anilistId,
          e.key,
          requestedEpisode: e.value,
          isCompleted: isCompleted,
          nextAiringAtSec: nextAiringAtSec,
        ),
      ),
    );
    return results.any((m) => m.isNotEmpty);
  }

  /// Fetches skip times for [episodeNumber] of [anilistId], checking memory
  /// and disk cache before querying Taizen. Never throws.
  Future<EpisodeSkipTimes?> getSkipTimes(
    int anilistId,
    int episodeNumber, {
    bool isCompleted = false,
    int? nextAiringAtSec,
  }) async {
    if (anilistId <= 0 || episodeNumber <= 0) return null;
    final page = _pageForEpisode(episodeNumber);
    final cacheKey = '${anilistId}_$page';

    final cached = _pageCache[cacheKey];
    if (cached != null) return cached[episodeNumber]?.skipTimes;

    final result = await _loadPage(
      anilistId,
      page,
      requestedEpisode: episodeNumber,
      isCompleted: isCompleted,
      nextAiringAtSec: nextAiringAtSec,
    );
    return result[episodeNumber]?.skipTimes;
  }

  Future<Map<int, TaizenEpisodeData>> _loadPage(
    int anilistId,
    int page, {
    int? requestedEpisode,
    bool isCompleted = false,
    int? nextAiringAtSec,
  }) async {
    final cacheKey = '${anilistId}_$page';
    final cached = _pageCache[cacheKey];
    if (cached != null) return cached;

    final existing = _inFlight[cacheKey];
    if (existing != null) return existing;

    final future = _resolvePage(
      anilistId,
      page,
      cacheKey,
      requestedEpisode: requestedEpisode,
      isCompleted: isCompleted,
      nextAiringAtSec: nextAiringAtSec,
    );
    _inFlight[cacheKey] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(cacheKey);
    }
  }

  Future<Map<int, TaizenEpisodeData>> _resolvePage(
    int anilistId,
    int page,
    String cacheKey, {
    int? requestedEpisode,
    bool isCompleted = false,
    int? nextAiringAtSec,
  }) async {
    final disk = await _readDiskPage(cacheKey);
    if (disk != null) {
      _pageCache[cacheKey] = disk.episodes;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final hasRequestedEp =
          requestedEpisode == null || disk.episodes.containsKey(requestedEpisode);
      final isFresh =
          nowMs < disk.expiresAtMs && (isCompleted || hasRequestedEp);
      if (isFresh || !NetworkUtils().hasInternet) {
        return disk.episodes;
      }
    }

    if (!NetworkUtils().hasInternet) {
      return disk?.episodes ?? const {};
    }
    if (_cooldownUntil != null && DateTime.now().isBefore(_cooldownUntil!)) {
      return disk?.episodes ?? const {};
    }

    final fresh = await _fetchPage(
      anilistId,
      page,
      cacheKey,
      isCompleted: isCompleted,
      nextAiringAtSec: nextAiringAtSec,
    );
    return fresh.isNotEmpty ? fresh : (disk?.episodes ?? const {});
  }

  Future<Map<int, TaizenEpisodeData>> _fetchPage(
    int anilistId,
    int page,
    String cacheKey, {
    bool isCompleted = false,
    int? nextAiringAtSec,
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        _endpoint,
        data: {
          'query': _query,
          'variables': {
            'id': anilistId,
            'page': page,
            'perPage': _pageSize,
          },
        },
      );

      final rawList =
          (res.data?['data'] as Map?)?['anime']?['episodeList'] as List?;
      if (rawList == null) {
        _pageCache[cacheKey] = const {};
        return const {};
      }

      final parsed = <int, TaizenEpisodeData>{};
      int? latestEpNum;
      int? latestAiringAtSec;
      TaizenEpisodeData? latestEpData;

      for (final item in rawList) {
        if (item is! Map) continue;
        final isSpecial = (item['isSpecial'] as bool?) ?? false;
        if (isSpecial) continue;

        final epNum = (item['number'] as num?)?.toInt();
        if (epNum == null) continue;

        final rawTitle = item['title'] as Map?;
        final englishTitle = (rawTitle?['english'] as String?)?.trim();
        final romajiTitle = (rawTitle?['romaji'] as String?)?.trim();
        final title = (englishTitle != null && englishTitle.isNotEmpty)
            ? englishTitle
            : (romajiTitle != null && romajiTitle.isNotEmpty
                  ? romajiTitle
                  : null);

        final image = (item['image'] as String?)?.trim();
        final overview = (item['overview'] as String?)?.trim();
        final airingAt = (item['airingAt'] as num?)?.toInt();
        final airDateIso = (airingAt != null && airingAt > 0)
            ? DateTime.fromMillisecondsSinceEpoch(
                airingAt * 1000,
                isUtc: true,
              ).toIso8601String()
            : null;
        final runtimeMin = (item['runtime'] as num?)?.toInt();
        final durationSeconds =
            (runtimeMin != null && runtimeMin > 0) ? runtimeMin * 60 : null;

        final rawSkips = item['skipTimes'] as List?;
        final skipTimes = (rawSkips != null && rawSkips.isNotEmpty)
            ? _parseSkipTimes(rawSkips)
            : null;

        final data = TaizenEpisodeData(
          title: title,
          image: (image != null && image.isNotEmpty) ? image : null,
          overview: (overview != null && overview.isNotEmpty) ? overview : null,
          airDateIso: airDateIso,
          durationSeconds: durationSeconds,
          skipTimes:
              (skipTimes != null && !skipTimes.isEmpty) ? skipTimes : null,
        );
        parsed[epNum] = data;

        if (latestEpNum == null || epNum > latestEpNum) {
          latestEpNum = epNum;
          latestAiringAtSec = airingAt;
          latestEpData = data;
        }
      }

      _cooldownUntil = null;
      _pageCache[cacheKey] = parsed;

      if (parsed.isNotEmpty) {
        final expiresAtMs = _computeExpiresAtMs(
          isCompleted: isCompleted,
          nextAiringAtSec: nextAiringAtSec,
          latestAiringAtSec: latestAiringAtSec,
          latestEpData: latestEpData,
        );
        await _writeDiskPage(cacheKey, parsed, expiresAtMs);
      }
      return parsed;
    } catch (e) {
      _cooldownUntil = DateTime.now().add(const Duration(minutes: 5));
      log.d('TaizenSkipService fetch failed ($cacheKey): $e');
      return const {};
    }
  }

  int _computeExpiresAtMs({
    required bool isCompleted,
    int? nextAiringAtSec,
    int? latestAiringAtSec,
    TaizenEpisodeData? latestEpData,
  }) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (isCompleted) {
      return nowMs + _completedTtl.inMilliseconds;
    }

    // If the latest episode aired within the last 24h and still lacks skipTimes
    // or overview, use a short 6h TTL so community timestamps appear soon.
    if (latestAiringAtSec != null && latestEpData != null) {
      final ageMs = nowMs - (latestAiringAtSec * 1000);
      if (ageMs >= 0 &&
          ageMs < const Duration(hours: 24).inMilliseconds &&
          (latestEpData.skipTimes == null || latestEpData.overview == null)) {
        return nowMs + _airingFallbackTtl.inMilliseconds;
      }
    }

    if (nextAiringAtSec != null) {
      final nextMs = nextAiringAtSec * 1000;
      if (nextMs > nowMs) {
        final maxMs = nowMs + _maxAiringTtl.inMilliseconds;
        return nextMs < maxMs ? nextMs : maxMs;
      }
    }

    return nowMs + _airingFallbackTtl.inMilliseconds;
  }

  Future<({int expiresAtMs, Map<int, TaizenEpisodeData> episodes})?>
      _readDiskPage(String cacheKey) async {
    try {
      final dir = await _getCacheDir();
      if (dir == null) return null;
      final file = File('${dir.path}/$cacheKey.json');
      if (!await file.exists()) return null;

      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;

      final expiresAtMs = (decoded['expiresAtMs'] as num?)?.toInt() ?? 0;
      final rawEps = decoded['episodes'];
      if (rawEps is! Map) return null;

      final episodes = <int, TaizenEpisodeData>{};
      for (final entry in rawEps.entries) {
        final epNum = int.tryParse(entry.key.toString());
        if (epNum == null || entry.value is! Map) continue;
        episodes[epNum] = TaizenEpisodeData.fromJson(
          Map<String, dynamic>.from(entry.value as Map),
        );
      }
      return (expiresAtMs: expiresAtMs, episodes: episodes);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeDiskPage(
    String cacheKey,
    Map<int, TaizenEpisodeData> episodes,
    int expiresAtMs,
  ) async {
    try {
      final dir = await _getCacheDir();
      if (dir == null) return;
      final file = File('${dir.path}/$cacheKey.json');
      final payload = jsonEncode({
        'expiresAtMs': expiresAtMs,
        'episodes': {
          for (final entry in episodes.entries)
            entry.key.toString(): entry.value.toJson(),
        },
      });
      await file.writeAsString(payload);
    } catch (_) {}
  }

  EpisodeSkipTimes _parseSkipTimes(List rawSkips) {
    TimeRange? op;
    TimeRange? mixedOp;
    TimeRange? ed;
    TimeRange? mixedEd;
    TimeRange? recap;

    for (final entry in rawSkips) {
      if (entry is! Map) continue;
      final type = entry['type'] as String?;
      final start = (entry['startTime'] as num?)?.round();
      final end = (entry['endTime'] as num?)?.round();
      final epLen = (entry['episodeLength'] as num?)?.toDouble();

      if (type == null || start == null || end == null) continue;
      if (start < 0 || end <= start) continue;

      final range = TimeRange(start: start, end: end);
      switch (type) {
        case 'OP':
          op ??= range;
        case 'MIXED_OP':
          mixedOp ??= range;
        case 'ED':
          if (epLen != null && epLen > 180 && start < 60) continue;
          if (ed == null || range.start > ed.start) ed = range;
        case 'MIXED_ED':
          if (epLen != null && epLen > 180 && start < 60) continue;
          if (mixedEd == null || range.start > mixedEd.start) mixedEd = range;
        case 'RECAP':
          recap ??= range;
      }
    }

    return EpisodeSkipTimes(
      intro: op ?? mixedOp,
      outro: ed ?? mixedEd,
      recap: recap,
    );
  }
}
