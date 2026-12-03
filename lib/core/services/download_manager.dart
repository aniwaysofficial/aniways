import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'package:aniways/core/database/app_database.dart';
import 'package:aniways/core/database/repositories/download_repository.dart';
import 'package:aniways/core/logger.dart';
import 'package:aniways/core/network/extractor_service.dart';
import 'package:aniways/core/services/background_download_service.dart';
import 'package:aniways/core/services/notification_service.dart';
import 'package:aniways/core/storage/shared_preferences_service.dart';
import 'package:aniways/core/subtitles/ass_converter.dart';
import 'package:aniways/models/anime_media.dart';

/// Represents a queued or active download request.
class _QueuedDownloadTask {
  _QueuedDownloadTask({
    required this.anime,
    required this.episodeNumber,
    required this.audio,
    this.episodeTitle,
    this.episodeThumbnail,
    this.preferredProviderId,
    this.preferredQuality,
    this.episodeIdHint,
    this.selectedStreamAudios,
  });

  final AnimeMedia anime;
  final int episodeNumber;
  final String audio;
  final String? episodeTitle;
  final String? episodeThumbnail;
  final String? preferredProviderId;
  final String? preferredQuality;
  final String? episodeIdHint;
  final List<String>? selectedStreamAudios;

  String get key => DownloadManager.taskKey(anime.id, episodeNumber, audio);
}

/// Manages offline episode downloads (HLS `.m3u8` + segments, MP4, and `.vtt`
/// subtitles) inside `<appExternalStorage>/.downloads/` with `.nomedia` protection.
class DownloadManager {
  DownloadManager._internal();
  static final DownloadManager instance = DownloadManager._internal();
  factory DownloadManager() => instance;

  static String taskKey(int animeId, int episodeNumber, String audio) =>
      '${animeId}_${episodeNumber}_$audio';

  final DownloadRepository _repo = DownloadRepository.instance;
  final SharedPreferencesService _prefs = SharedPreferencesService();

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 45),
      followRedirects: true,
    ),
  );

  /// Live fractional progress `[0.0..1.0]` keyed by [taskKey].
  final ValueNotifier<Map<String, double>> progressNotifier = ValueNotifier({});

  /// Ordered keys currently waiting in the download queue.
  List<String> get queuedKeys =>
      _queue.map((t) => t.key).toList(growable: false);

  final List<_QueuedDownloadTask> _queue = [];
  final Map<String, _QueuedDownloadTask> _waitingNetworkTasks = {};
  final Map<String, CancelToken> _activeCancelTokens = {};
  final Set<String> _pausedOrCanceledKeys = {};
  final Map<String, DateTime> _lastNotifTick = {};
  final Map<String, int> _lastNotifPct = {};
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  bool _isProcessingQueue = false;

  /// Returns `<appExternalStorage>/.downloads` and creates `.nomedia` so
  /// Android MediaStore / Gallery never indexes offline episodes.
  Future<Directory> getDownloadsRoot() async {
    Directory? baseDir;
    try {
      baseDir = await getExternalStorageDirectory();
    } catch (_) {}
    baseDir ??= await getApplicationDocumentsDirectory();

    final root = Directory('${baseDir.path}${Platform.pathSeparator}.downloads');
    if (!await root.exists()) {
      await root.create(recursive: true);
    }

    final nomedia = File('${root.path}${Platform.pathSeparator}.nomedia');
    if (!await nomedia.exists()) {
      try {
        await nomedia.create();
      } catch (_) {}
    }
    return root;
  }

  Future<Directory> _getEpisodeDir(
    int animeId,
    int episodeNumber,
    String audio,
  ) async {
    final root = await getDownloadsRoot();
    final sep = Platform.pathSeparator;
    final dir = Directory('${root.path}$sep$animeId$sep$audio${sep}ep_$episodeNumber');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Computes total bytes occupied on disk inside `.downloads/`.
  Future<int> getTotalStorageBytes() async {
    try {
      final root = await getDownloadsRoot();
      if (!await root.exists()) return 0;
      int total = 0;
      await for (final entity in root.list(recursive: true, followLinks: false)) {
        if (entity is File) {
          try {
            total += await entity.length();
          } catch (_) {}
        }
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  /// Enqueues an episode for download. If already completed, does nothing.
  Future<void> enqueueEpisode({
    required AnimeMedia anime,
    required int episodeNumber,
    required String audio,
    String? episodeTitle,
    String? episodeThumbnail,
    String? preferredProviderId,
    String? preferredQuality,
    String? episodeIdHint,
    List<String>? selectedStreamAudios,
  }) async {
    final key = taskKey(anime.id, episodeNumber, audio);
    _pausedOrCanceledKeys.remove(key);
    _waitingNetworkTasks.remove(key);

    final existing = await _repo.getDownload(anime.id, episodeNumber, audio);
    if (existing != null && existing.status == DownloadStatus.completed) {
      final f = File(existing.localVideoPath);
      if (await f.exists()) return;
    }

    await _repo.ensureAnimeRecord(anime);
    final epDir = await _getEpisodeDir(anime.id, episodeNumber, audio);
    final quality = preferredQuality ?? _prefs.downloadQuality;

    await _repo.upsertDownload(
      DownloadedEpisodesCompanion.insert(
        animeId: anime.id,
        episodeNumber: episodeNumber,
        audio: Value(audio),
        episodeTitle: Value(episodeTitle ?? existing?.episodeTitle),
        episodeThumbnail: Value(episodeThumbnail ?? existing?.episodeThumbnail),
        providerId: Value(preferredProviderId ?? existing?.providerId),
        quality: Value(quality),
        localDir: epDir.path,
        localVideoPath: existing?.localVideoPath ?? '',
        status: const Value(DownloadStatus.queued),
        errorMessage: const Value(null),
        downloadedBytes: Value(existing?.downloadedBytes ?? 0),
        totalBytes: Value(existing?.totalBytes ?? 0),
        updatedAt: Value(DateTime.now()),
      ),
    );

    _queue.removeWhere((t) => t.key == key);
    _queue.add(
      _QueuedDownloadTask(
        anime: anime,
        episodeNumber: episodeNumber,
        audio: audio,
        episodeTitle: episodeTitle ?? existing?.episodeTitle,
        episodeThumbnail: episodeThumbnail ?? existing?.episodeThumbnail,
        preferredProviderId: preferredProviderId ?? existing?.providerId,
        preferredQuality: quality,
        episodeIdHint: episodeIdHint,
        selectedStreamAudios: selectedStreamAudios,
      ),
    );

    _pumpQueue();
  }

  /// Restores any downloads left in `queued` or `downloading` state from a
  /// previous app session and resumes processing the queue.
  Future<void> restorePendingDownloads() async {
    try {
      final all = await _repo.watchAllDownloads().first;
      final pending = all.where(
        (item) =>
            item.episode.status == DownloadStatus.queued ||
            item.episode.status == DownloadStatus.downloading,
      );
      for (final item in pending) {
        final key = taskKey(
          item.anime.id,
          item.episode.episodeNumber,
          item.episode.audio,
        );
        if (_queue.any((t) => t.key == key) ||
            _activeCancelTokens.containsKey(key)) {
          continue;
        }
        await resumeDownload(item);
      }
    } catch (e) {
      log.w('Failed to restore pending downloads: $e');
    }
  }

  /// Enqueues multiple episodes in order.
  Future<void> enqueueBatch({
    required AnimeMedia anime,
    required List<EpisodeItem> episodes,
    required String audio,
    String? preferredProviderId,
    String? preferredQuality,
    List<String>? selectedStreamAudios,
  }) async {
    for (final ep in episodes) {
      await enqueueEpisode(
        anime: anime,
        episodeNumber: ep.number,
        audio: audio,
        episodeTitle: ep.title,
        episodeThumbnail: ep.image,
        preferredProviderId: preferredProviderId,
        preferredQuality: preferredQuality,
        episodeIdHint: ep.id,
        selectedStreamAudios: selectedStreamAudios,
      );
    }
  }

  final Map<String, List<({String name, String? language, bool isDefault})>>
      _streamAudioProbeCache = {};

  String _streamAudioCacheKey({
    required int animeId,
    String? preferredProviderId,
    required String audio,
  }) =>
      '${animeId}_${preferredProviderId ?? ''}_$audio';

  final Map<String, List<String>> _localAudioTracksCache = {};

  /// Reads the `#EXT-X-MEDIA:TYPE=AUDIO` track names from a completed
  /// local HLS `master.m3u8` (cached in memory per [localPath]).
  List<String> getDownloadedAudioTracks(String? localPath) {
    if (localPath == null ||
        localPath.isEmpty ||
        !localPath.toLowerCase().endsWith('.m3u8')) {
      return const [];
    }
    final cached = _localAudioTracksCache[localPath];
    if (cached != null) return cached;

    try {
      final file = File(localPath);
      if (!file.existsSync()) return const [];
      final content = file.readAsStringSync();
      final typeRegex = RegExp(r'TYPE=AUDIO\b', caseSensitive: false);
      final nameRegex = RegExp(r'NAME="([^"]+)"');
      final langRegex = RegExp(r'LANGUAGE="([^"]+)"');
      final names = <String>[];
      for (final raw in content.split('\n')) {
        final line = raw.trim();
        if (!line.startsWith('#EXT-X-MEDIA:') || !typeRegex.hasMatch(line)) {
          continue;
        }
        final name = nameRegex.firstMatch(line)?.group(1)?.trim();
        final lang = langRegex.firstMatch(line)?.group(1)?.trim();
        final label = (name != null && name.isNotEmpty)
            ? name
            : (lang != null && lang.isNotEmpty ? lang.toUpperCase() : '');
        if (label.isNotEmpty && !names.contains(label)) {
          names.add(label);
        }
      }
      _localAudioTracksCache[localPath] = names;
      return names;
    } catch (_) {
      return const [];
    }
  }

  /// Human-readable audio badge (`SUB`, `DUB`, or `MULTI`) for a downloaded,
  /// downloading, or queued episode.
  String formatEpisodeAudioLabel(DownloadedEpisode ep) {
    final tracks = getDownloadedAudioTracks(ep.localVideoPath);
    if (tracks.length > 1) return 'MULTI';
    if (tracks.length == 1) {
      return _singleTrackCategory(tracks.first, fallback: ep.audio);
    }

    final key = '${ep.animeId}_${ep.episodeNumber}_${ep.audio}';
    final queued = _queue.where((t) => t.key == key).firstOrNull;
    final activeSel =
        queued?.selectedStreamAudios ??
        _prefs.getPreferredDownloadStreamAudios(ep.animeId);
    if (activeSel != null && activeSel.length > 1) return 'MULTI';
    if (activeSel != null && activeSel.length == 1) {
      return _singleTrackCategory(activeSel.first, fallback: ep.audio);
    }
    return ep.audio.toUpperCase();
  }

  String _singleTrackCategory(String trackName, {required String fallback}) {
    if (SharedPreferencesService.matchesAudioTrack(
      'japanese',
      label: trackName,
    )) {
      return 'SUB';
    }
    final lower = trackName.trim().toLowerCase();
    if (lower == 'audio' || lower == 'default') {
      return fallback.toUpperCase();
    }
    return 'DUB';
  }

  /// Returns cached embedded audio tracks for [anime] if already probed/downloaded
  /// in this session, or `null` if unknown.
  List<({String name, String? language, bool isDefault})>?
      getCachedStreamAudioTracks({
    required int animeId,
    String? preferredProviderId,
    required String audio,
  }) {
    return _streamAudioProbeCache[_streamAudioCacheKey(
      animeId: animeId,
      preferredProviderId: preferredProviderId,
      audio: audio,
    )];
  }

  /// Probes the HLS master playlist for [episodeNumber] to see if it exposes
  /// multiple demuxed `#EXT-X-MEDIA:TYPE=AUDIO` tracks.
  Future<List<({String name, String? language, bool isDefault})>>
      probeStreamAudioTracks({
    required AnimeMedia anime,
    required int episodeNumber,
    required String audio,
    String? preferredProviderId,
    String? episodeIdHint,
  }) async {
    final cacheKey = _streamAudioCacheKey(
      animeId: anime.id,
      preferredProviderId: preferredProviderId,
      audio: audio,
    );
    final cached = _streamAudioProbeCache[cacheKey];
    if (cached != null) return cached;

    try {
      final resolved = await _resolveDownloadSource(
        _QueuedDownloadTask(
          anime: anime,
          episodeNumber: episodeNumber,
          audio: audio,
          preferredProviderId: preferredProviderId,
          episodeIdHint: episodeIdHint,
        ),
      );
      if (resolved == null) return const [];
      final source = resolved.$2;
      final url = source.url;
      if (source.type == StreamType.mp4 &&
          !url.toLowerCase().contains('.m3u8')) {
        _streamAudioProbeCache[cacheKey] = const [];
        return const [];
      }
      final headers = source.headers.isEmpty ? null : source.headers;
      final resp = await _dio
          .get<String>(
            url,
            options: Options(headers: headers, responseType: ResponseType.plain),
          )
          .timeout(const Duration(seconds: 12));
      final masterContent = resp.data ?? '';
      final masterUri = Uri.parse(url);
      final variant = _pickHlsVariant(
        masterContent: masterContent,
        baseUri: masterUri,
        preferredQuality: _prefs.downloadQuality,
      );
      if (variant == null) return const [];
      final tracks = _pickHlsAudioTracks(
        masterContent: masterContent,
        baseUri: masterUri,
        audioGroupId: variant.audioGroupId,
        preferredStreamAudio: _prefs.getPreferredStreamAudio(anime.id),
      );
      final result = tracks
          .map((t) => (name: t.name, language: t.language, isDefault: t.isDefault))
          .toList();
      _streamAudioProbeCache[cacheKey] = result;
      return result;
    } catch (e) {
      log.d('probeStreamAudioTracks skipped/failed: $e');
      return const [];
    }
  }

  void _cancelActiveToken(String key, String reason) {
    final token = _activeCancelTokens[key];
    if (token != null && !token.isCancelled) {
      token.cancel(reason);
    }
  }

  Future<void> pauseDownload(
    int animeId,
    int episodeNumber,
    String audio,
  ) async {
    final key = taskKey(animeId, episodeNumber, audio);
    _pausedOrCanceledKeys.add(key);
    _waitingNetworkTasks.remove(key);
    _lastNotifTick.remove(key);
    _lastNotifPct.remove(key);
    _queue.removeWhere((t) => t.key == key);
    _cancelActiveToken(key, 'Paused by user');
    await _repo.updateStatus(
      animeId: animeId,
      episodeNumber: episodeNumber,
      audio: audio,
      status: DownloadStatus.paused,
    );
  }

  Future<void> resumeDownload(DownloadItem item) async {
    await enqueueEpisode(
      anime: item.anime,
      episodeNumber: item.episode.episodeNumber,
      audio: item.episode.audio,
      episodeTitle: item.episode.episodeTitle,
      episodeThumbnail: item.episode.episodeThumbnail,
      preferredProviderId: item.episode.providerId,
      preferredQuality: item.episode.quality,
    );
  }

  /// Pauses all currently downloading or queued items atomically so the queue
  /// loop cannot pop the next queued episode while DB updates are awaiting.
  Future<void> pauseAllDownloads(Iterable<DownloadItem> items) async {
    final toPause = items.where((item) {
      final status = item.episode.status;
      return status == DownloadStatus.downloading ||
          status == DownloadStatus.queued;
    }).toList();

    for (final item in toPause) {
      final key = taskKey(
        item.anime.id,
        item.episode.episodeNumber,
        item.episode.audio,
      );
      _pausedOrCanceledKeys.add(key);
      _waitingNetworkTasks.remove(key);
      _lastNotifTick.remove(key);
      _lastNotifPct.remove(key);
      _queue.removeWhere((t) => t.key == key);
      _cancelActiveToken(key, 'Paused by user');
    }

    for (final item in toPause) {
      await _repo.updateStatus(
        animeId: item.anime.id,
        episodeNumber: item.episode.episodeNumber,
        audio: item.episode.audio,
        status: DownloadStatus.paused,
      );
    }
  }

  /// Cancels and deletes all non-completed queue items atomically.
  Future<void> clearQueue(Iterable<DownloadItem> activeItems) async {
    final toClear = activeItems
        .where((i) => i.episode.status != DownloadStatus.completed)
        .toList();
    if (toClear.isEmpty) return;

    for (final item in toClear) {
      final key = taskKey(
        item.anime.id,
        item.episode.episodeNumber,
        item.episode.audio,
      );
      _pausedOrCanceledKeys.add(key);
      _waitingNetworkTasks.remove(key);
      _lastNotifTick.remove(key);
      _lastNotifPct.remove(key);
      _queue.removeWhere((t) => t.key == key);
      _cancelActiveToken(key, 'Queue cleared');
      _clearProgress(key);
    }

    for (final item in toClear) {
      await cancelAndDeleteDownload(
        item.anime.id,
        item.episode.episodeNumber,
        item.episode.audio,
      );
    }
  }

  /// Moves a queued download to the front of the queue so it runs next.
  Future<void> prioritizeQueuedDownload(DownloadItem item) async {
    final key = taskKey(
      item.anime.id,
      item.episode.episodeNumber,
      item.episode.audio,
    );
    _pausedOrCanceledKeys.remove(key);
    _waitingNetworkTasks.remove(key);
    final idx = _queue.indexWhere((t) => t.key == key);
    if (idx > 0) {
      final task = _queue.removeAt(idx);
      _queue.insert(0, task);
    } else if (idx == -1 && !_activeCancelTokens.containsKey(key)) {
      _queue.insert(
        0,
        _QueuedDownloadTask(
          anime: item.anime,
          episodeNumber: item.episode.episodeNumber,
          audio: item.episode.audio,
          episodeTitle: item.episode.episodeTitle,
          episodeThumbnail: item.episode.episodeThumbnail,
          preferredProviderId: item.episode.providerId,
          preferredQuality: item.episode.quality,
        ),
      );
      _pumpQueue();
    }
  }

  /// Resumes/retries all paused or failed items in episode order.
  Future<void> resumeAllDownloads(Iterable<DownloadItem> items) async {
    final sorted = items
        .where(
          (i) =>
              i.episode.status == DownloadStatus.paused ||
              i.episode.status == DownloadStatus.failed,
        )
        .toList()
      ..sort((a, b) {
        final animeCmp = a.anime.id.compareTo(b.anime.id);
        if (animeCmp != 0) return animeCmp;
        return a.episode.episodeNumber.compareTo(b.episode.episodeNumber);
      });
    for (final item in sorted) {
      await resumeDownload(item);
    }
  }

  Future<void> cancelAndDeleteDownload(
    int animeId,
    int episodeNumber,
    String audio,
  ) async {
    final key = taskKey(animeId, episodeNumber, audio);
    _pausedOrCanceledKeys.add(key);
    _waitingNetworkTasks.remove(key);
    _lastNotifTick.remove(key);
    _lastNotifPct.remove(key);
    _queue.removeWhere((t) => t.key == key);
    _cancelActiveToken(key, 'Canceled by user');

    final row = await _repo.getDownload(animeId, episodeNumber, audio);
    if (row != null && row.localVideoPath.isNotEmpty) {
      _localAudioTracksCache.remove(row.localVideoPath);
    }
    await _repo.deleteDownload(animeId, episodeNumber, audio);
    _clearProgress(key);

    if (row != null && row.localDir.isNotEmpty) {
      try {
        final dir = Directory(row.localDir);
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      } catch (e) {
        log.w('Failed to delete download dir: $e');
      }
    }
  }

  Future<void> deleteAnimeDownloads(int animeId) async {
    final rows = await _repo.getAnimeDownloadRows(animeId);
    for (final row in rows) {
      if (row.localVideoPath.isNotEmpty) {
        _localAudioTracksCache.remove(row.localVideoPath);
      }
      final key = taskKey(animeId, row.episodeNumber, row.audio);
      _pausedOrCanceledKeys.add(key);
      _waitingNetworkTasks.remove(key);
      _lastNotifTick.remove(key);
      _lastNotifPct.remove(key);
      _queue.removeWhere((t) => t.key == key);
      _cancelActiveToken(key, 'Anime downloads deleted');
      _clearProgress(key);
    }
    await _repo.deleteAnimeDownloads(animeId);

    try {
      final root = await getDownloadsRoot();
      final animeDir = Directory('${root.path}${Platform.pathSeparator}$animeId');
      if (await animeDir.exists()) {
        await animeDir.delete(recursive: true);
      }
    } catch (e) {
      log.w('Failed to delete anime downloads folder: $e');
    }
  }

  /// Cancels and deletes offline downloads for specific [episodeNumbers] in [audio].
  Future<void> deleteEpisodesDownloads(
    int animeId,
    Iterable<int> episodeNumbers,
    String audio,
  ) async {
    for (final epNum in episodeNumbers.toSet()) {
      await cancelAndDeleteDownload(animeId, epNum, audio);
    }
  }

  void _setProgress(
    String key,
    double value, {
    _QueuedDownloadTask? task,
  }) {
    final clamped = value.clamp(0.0, 1.0);
    final prev = progressNotifier.value[key] ?? -1.0;
    if ((clamped - prev).abs() >= 0.005 || clamped >= 1.0) {
      final next = Map<String, double>.from(progressNotifier.value);
      next[key] = clamped;
      progressNotifier.value = next;
    }

    if (task != null) {
      final pct = (clamped * 100).round();
      final now = DateTime.now();
      final lastTick = _lastNotifTick[key];
      final lastPct = _lastNotifPct[key] ?? -1;
      if (lastTick == null ||
          now.difference(lastTick).inMilliseconds >= 750 ||
          (pct - lastPct).abs() >= 3) {
        _lastNotifTick[key] = now;
        _lastNotifPct[key] = pct;
        unawaited(
          BackgroundDownloadService.instance.update(
            'episode_downloads',
            title: task.anime.title,
            body:
                'Downloading Episode ${task.episodeNumber} (${task.audio.toUpperCase()}) · $pct%',
            progress: pct,
          ),
        );
      }
    }
  }

  void _clearProgress(String key) {
    if (!progressNotifier.value.containsKey(key)) return;
    final next = Map<String, double>.from(progressNotifier.value);
    next.remove(key);
    progressNotifier.value = next;
  }

  void _pumpQueue() {
    if (_isProcessingQueue || _queue.isEmpty) return;
    _isProcessingQueue = true;
    unawaited(_processNext());
  }

  Future<void> _processNext() async {
    await BackgroundDownloadService.instance.acquire(
      'episode_downloads',
      title: 'Aniways Downloads',
      body: 'Preparing episode download...',
    );
    try {
      while (_queue.isNotEmpty) {
        final task = _queue.removeAt(0);
        if (_pausedOrCanceledKeys.contains(task.key)) continue;
        unawaited(
          BackgroundDownloadService.instance.update(
            'episode_downloads',
            title: task.anime.title,
            body: 'Downloading Episode ${task.episodeNumber}...',
          ),
        );
        await _executeTask(task);
      }
    } finally {
      await BackgroundDownloadService.instance.release('episode_downloads');
      _isProcessingQueue = false;
      if (_queue.isNotEmpty) {
        _pumpQueue();
      }
    }
  }

  Future<bool> _hasAllowedNetwork() async {
    try {
      final results = await Connectivity().checkConnectivity();
      if (results.every((r) => r == ConnectivityResult.none)) return false;
      if (!_prefs.downloadWifiOnly) return true;
      return results.contains(ConnectivityResult.wifi) ||
          results.contains(ConnectivityResult.ethernet);
    } catch (_) {
      return true;
    }
  }

  void _ensureConnectivityListener() {
    _connectivitySub ??= Connectivity().onConnectivityChanged.listen((results) async {
      if (_waitingNetworkTasks.isEmpty) return;
      final hasAny = !results.every((r) => r == ConnectivityResult.none);
      if (!hasAny) return;
      if (_prefs.downloadWifiOnly &&
          !results.contains(ConnectivityResult.wifi) &&
          !results.contains(ConnectivityResult.ethernet)) {
        return;
      }

      final toResume = _waitingNetworkTasks.values.toList();
      _waitingNetworkTasks.clear();
      for (final task in toResume) {
        if (_pausedOrCanceledKeys.contains(task.key)) continue;
        await _repo.updateStatus(
          animeId: task.anime.id,
          episodeNumber: task.episodeNumber,
          audio: task.audio,
          status: DownloadStatus.queued,
          errorMessage: null,
        );
        _queue.removeWhere((t) => t.key == task.key);
        _queue.add(task);
      }
      _pumpQueue();
    });
  }

  Future<void> _parkForNetwork(
    _QueuedDownloadTask task, {
    required String reason,
  }) async {
    _waitingNetworkTasks[task.key] = task;
    _ensureConnectivityListener();
    await _repo.updateStatus(
      animeId: task.anime.id,
      episodeNumber: task.episodeNumber,
      audio: task.audio,
      status: DownloadStatus.paused,
      errorMessage: reason,
    );
  }

  Future<bool> _isNetworkUnavailableError(Object error) async {
    if (error is DioException) {
      if (error.type == DioExceptionType.badResponse) return false;
      if (error.type == DioExceptionType.connectionError ||
          error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout ||
          error.error is SocketException) {
        return true;
      }
    }
    if (error is SocketException) return true;
    final msg = error.toString().toLowerCase();
    if (msg.contains('socketexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('network is unreachable') ||
        msg.contains('connection reset') ||
        msg.contains('connection closed')) {
      return true;
    }
    try {
      final results = await Connectivity().checkConnectivity();
      return results.every((r) => r == ConnectivityResult.none);
    } catch (_) {
      return false;
    }
  }

  Future<void> _executeTask(_QueuedDownloadTask task) async {
    if (_pausedOrCanceledKeys.contains(task.key)) return;
    final cancelToken = CancelToken();
    _activeCancelTokens[task.key] = cancelToken;

    try {
      if (!await _hasAllowedNetwork()) {
        if (_pausedOrCanceledKeys.contains(task.key)) return;
        final results = await Connectivity().checkConnectivity().catchError(
          (_) => const <ConnectivityResult>[],
        );
        final isOffline =
            results.isNotEmpty &&
            results.every((r) => r == ConnectivityResult.none);
        await _parkForNetwork(
          task,
          reason: isOffline ? 'Waiting for network' : 'Waiting for Wi-Fi',
        );
        return;
      }
      if (_pausedOrCanceledKeys.contains(task.key)) return;

      await _repo.updateStatus(
        animeId: task.anime.id,
        episodeNumber: task.episodeNumber,
        audio: task.audio,
        status: DownloadStatus.downloading,
      );

      final resolved = await _resolveDownloadSource(task);
      if (resolved == null) {
        throw Exception('No downloadable stream found across providers');
      }
      if (_pausedOrCanceledKeys.contains(task.key)) return;

      final (watchResult, source, providerId) = resolved;
      final epDir = await _getEpisodeDir(
        task.anime.id,
        task.episodeNumber,
        task.audio,
      );

      // 1. Download subtitles
      final downloadedSubs = await _downloadSubtitles(
        subtitles: source.subtitles,
        epDir: epDir,
        extraHeaders: source.headers,
        cancelToken: cancelToken,
      );

      // 2. Download video (HLS or MP4)
      final String localVideoPath;
      int finalBytes = 0;
      if (source.type == StreamType.mp4) {
        localVideoPath = await _downloadMp4(
          task: task,
          source: source,
          epDir: epDir,
          cancelToken: cancelToken,
        );
        finalBytes = await File(localVideoPath).length();
      } else {
        final (m3u8Path, totalDirBytes) = await _downloadHls(
          task: task,
          source: source,
          epDir: epDir,
          cancelToken: cancelToken,
        );
        localVideoPath = m3u8Path;
        finalBytes = totalDirBytes;
      }

      if (_pausedOrCanceledKeys.contains(task.key)) return;

      await _repo.upsertDownload(
        DownloadedEpisodesCompanion.insert(
          animeId: task.anime.id,
          episodeNumber: task.episodeNumber,
          audio: Value(task.audio),
          episodeTitle: Value(task.episodeTitle),
          episodeThumbnail: Value(task.episodeThumbnail),
          providerId: Value(providerId),
          quality: Value(task.preferredQuality ?? _prefs.downloadQuality),
          localDir: epDir.path,
          localVideoPath: localVideoPath,
          subtitlesJson: Value(
            json.encode(downloadedSubs.map((s) => s.toJson()).toList()),
          ),
          introStart: Value(watchResult.intro?.start),
          introEnd: Value(watchResult.intro?.end),
          outroStart: Value(watchResult.outro?.start),
          outroEnd: Value(watchResult.outro?.end),
          downloadedBytes: Value(finalBytes),
          totalBytes: Value(finalBytes),
          status: const Value(DownloadStatus.completed),
          errorMessage: const Value(null),
          updatedAt: Value(DateTime.now()),
        ),
      );
      _setProgress(task.key, 1.0);
      _lastNotifTick.remove(task.key);
      _lastNotifPct.remove(task.key);
      unawaited(
        NotificationService.instance.showDownloadCompletedNotification(
          animeId: task.anime.id,
          animeTitle: task.anime.title,
          episodeNumber: task.episodeNumber,
          audio: task.audio,
        ),
      );
    } on DioException catch (e) {
      if (CancelToken.isCancel(e) || _pausedOrCanceledKeys.contains(task.key)) {
        return;
      }
      if (await _isNetworkUnavailableError(e)) {
        log.i('Download waiting for network (${task.key}): ${e.message}');
        await _parkForNetwork(task, reason: 'Waiting for network');
        return;
      }
      log.w('Download DioException (${task.key}): ${e.message}');
      final friendlyErr = e.response?.statusCode == 429
          ? 'Rate limited by server (429)'
          : (e.message ?? 'Network error');
      await _repo.updateStatus(
        animeId: task.anime.id,
        episodeNumber: task.episodeNumber,
        audio: task.audio,
        status: DownloadStatus.failed,
        errorMessage: friendlyErr,
      );
      unawaited(
        NotificationService.instance.showDownloadFailedNotification(
          animeId: task.anime.id,
          animeTitle: task.anime.title,
          episodeNumber: task.episodeNumber,
          audio: task.audio,
          errorMessage: friendlyErr,
        ),
      );
    } catch (e) {
      if (_pausedOrCanceledKeys.contains(task.key)) return;
      if (await _isNetworkUnavailableError(e)) {
        log.i('Download waiting for network (${task.key}): $e');
        await _parkForNetwork(task, reason: 'Waiting for network');
        return;
      }
      log.w('Download failed (${task.key}): $e');
      final msg = e.toString().replaceFirst('Exception: ', '');
      await _repo.updateStatus(
        animeId: task.anime.id,
        episodeNumber: task.episodeNumber,
        audio: task.audio,
        status: DownloadStatus.failed,
        errorMessage: msg,
      );
      unawaited(
        NotificationService.instance.showDownloadFailedNotification(
          animeId: task.anime.id,
          animeTitle: task.anime.title,
          episodeNumber: task.episodeNumber,
          audio: task.audio,
          errorMessage: msg,
        ),
      );
    } finally {
      _activeCancelTokens.remove(task.key);
    }
  }

  /// Resolves a playable HLS/MP4 [StreamSource], trying [preferredProviderId]
  /// first and falling back across other enabled providers that have the episode.
  Future<(WatchResult, StreamSource, String)?> _resolveDownloadSource(
    _QueuedDownloadTask task,
  ) async {
    final audioEnum =
        task.audio == 'dub' ? StreamAudio.dub : StreamAudio.sub;

    Future<(WatchResult, StreamSource, String)?> tryEpisode(
      EpisodeItem ep,
      String providerId,
    ) async {
      try {
        final result = await extractorService.watch(ep);
        final candidates = result.playableStreams
            .where(
              (s) => s.type == StreamType.hls || s.type == StreamType.mp4,
            )
            .toList();
        if (candidates.isEmpty) return null;
        final preferred = candidates.where((s) => s.isActive).firstOrNull ??
            candidates.first;
        return (result, preferred, providerId);
      } catch (_) {
        return null;
      }
    }

    // 1. Try explicit episode ID hint + preferred provider first
    if (task.episodeIdHint != null &&
        task.episodeIdHint!.isNotEmpty &&
        task.preferredProviderId != null &&
        task.preferredProviderId!.isNotEmpty) {
      final hit = await tryEpisode(
        EpisodeItem(
          id: task.episodeIdHint!,
          number: task.episodeNumber,
          title: task.episodeTitle ?? 'Episode ${task.episodeNumber}',
          audio: audioEnum,
        ),
        task.preferredProviderId!,
      );
      if (hit != null) return hit;
    }

    // 2. Query available providers and fall back across online providers
    final providers = (await extractorService.providers())
        .where((p) => p.isOnline && p.supports(audioEnum))
        .where((p) => task.anime.isAdult ? true : !p.isAdult)
        .toList()
      ..sort((a, b) {
        if (a.id == task.preferredProviderId) return -1;
        if (b.id == task.preferredProviderId) return 1;
        return 0;
      });

    for (final p in providers) {
      if (_pausedOrCanceledKeys.contains(task.key)) return null;
      final provEps = await extractorService.episodes(task.anime.id, p.id);
      if (provEps == null) continue;
      final list = provEps.forAudio(audioEnum);
      final ep = list.cast<EpisodeItem?>().firstWhere(
            (e) => e?.number == task.episodeNumber,
            orElse: () => null,
          );
      if (ep == null) continue;
      final hit = await tryEpisode(ep, p.id);
      if (hit != null) return hit;
    }

    return null;
  }

  Future<List<DownloadedSubtitle>> _downloadSubtitles({
    required List<SubtitleTrack> subtitles,
    required Directory epDir,
    required Map<String, String> extraHeaders,
    required CancelToken cancelToken,
  }) async {
    final out = <DownloadedSubtitle>[];
    for (int i = 0; i < subtitles.length; i++) {
      final track = subtitles[i];
      try {
        final mergedHeaders = <String, String>{
          ...extraHeaders,
          ...track.headers,
        };
        final resp = await _dio.get<String>(
          track.url,
          cancelToken: cancelToken,
          options: Options(
            headers: mergedHeaders.isEmpty ? null : mergedHeaders,
            responseType: ResponseType.plain,
          ),
        );
        final raw = resp.data;
        if (raw == null || raw.trim().isEmpty) continue;

        final lowerUrl = track.url.toLowerCase();
        final isAss =
            lowerUrl.contains('.ass') ||
            lowerUrl.contains('.ssa') ||
            raw.contains('[Script Info]') ||
            raw.contains('[V4+ Styles]');

        final content = isAss ? convertAssToVtt(raw) : raw;
        final ext = lowerUrl.contains('.srt') && !isAss ? 'srt' : 'vtt';
        final safeLang = track.srclang.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
        final fileName = 'sub_${i}_${safeLang.isEmpty ? 'und' : safeLang}.$ext';
        final file = File('${epDir.path}${Platform.pathSeparator}$fileName');
        await file.writeAsString(content);

        out.add(
          DownloadedSubtitle(
            localPath: file.path,
            label: track.label,
            srclang: track.srclang,
            isDefault: track.isDefault,
          ),
        );
      } catch (e) {
        log.w('Subtitle download skipped (${track.label}): $e');
      }
    }
    return out;
  }

  Future<String> _downloadMp4({
    required _QueuedDownloadTask task,
    required StreamSource source,
    required Directory epDir,
    required CancelToken cancelToken,
  }) async {
    final finalFile = File('${epDir.path}${Platform.pathSeparator}video.mp4');
    if (await finalFile.exists() && await finalFile.length() > 0) {
      return finalFile.path;
    }

    final partFile = File('${epDir.path}${Platform.pathSeparator}video.mp4.part');
    final existingBytes = await partFile.exists() ? await partFile.length() : 0;

    final headers = <String, String>{...source.headers};
    if (existingBytes > 0) {
      headers['Range'] = 'bytes=$existingBytes-';
    }

    int lastDbBytes = existingBytes;
    DateTime lastDbTick = DateTime.now();

    final resp = await _dio.get<ResponseBody>(
      source.url,
      cancelToken: cancelToken,
      options: Options(
        headers: headers.isEmpty ? null : headers,
        responseType: ResponseType.stream,
      ),
    );

    final statusCode = resp.statusCode ?? 200;
    final append = statusCode == 206 && existingBytes > 0;
    final contentLen =
        int.tryParse(resp.headers.value('content-length') ?? '') ?? 0;
    final totalBytes = append ? existingBytes + contentLen : contentLen;

    final sink = partFile.openWrite(
      mode: append ? FileMode.append : FileMode.write,
    );
    int received = append ? existingBytes : 0;

    try {
      await for (final chunk in resp.data!.stream) {
        if (cancelToken.isCancelled) break;
        sink.add(chunk);
        received += chunk.length;

        if (totalBytes > 0) {
          _setProgress(task.key, received / totalBytes, task: task);
        }
        final now = DateTime.now();
        if (now.difference(lastDbTick).inMilliseconds >= 700 ||
            received - lastDbBytes >= 512 * 1024) {
          lastDbTick = now;
          lastDbBytes = received;
          unawaited(
            _repo.updateProgress(
              animeId: task.anime.id,
              episodeNumber: task.episodeNumber,
              audio: task.audio,
              downloadedBytes: received,
              totalBytes: totalBytes > 0 ? totalBytes : received,
            ),
          );
        }
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    if (cancelToken.isCancelled) {
      throw DioException.requestCancelled(
        requestOptions: RequestOptions(path: source.url),
        reason: 'Canceled',
      );
    }

    if (await partFile.exists()) {
      await partFile.rename(finalFile.path);
    }
    return finalFile.path;
  }

  DateTime? _rateLimitUntil;

  /// Executes a `GET` request with automatic backoff on HTTP `429` / `503`
  /// (honoring `Retry-After` when provided) and a shared cooldown across workers.
  Future<Response<T>> _getWithRetry<T>(
    String url, {
    required CancelToken cancelToken,
    required Options options,
    int maxRetries = 4,
  }) async {
    for (int attempt = 0; ; attempt++) {
      final until = _rateLimitUntil;
      if (until != null) {
        final wait = until.difference(DateTime.now());
        if (wait > Duration.zero) {
          await Future.delayed(wait);
          if (cancelToken.isCancelled) {
            throw DioException.requestCancelled(
              requestOptions: RequestOptions(path: url),
              reason: 'Canceled',
            );
          }
        }
      }

      try {
        return await _dio.get<T>(
          url,
          cancelToken: cancelToken,
          options: options,
        );
      } on DioException catch (e) {
        final status = e.response?.statusCode;
        final isRateLimit = status == 429 || status == 503;
        if (!isRateLimit ||
            attempt >= maxRetries ||
            CancelToken.isCancel(e)) {
          rethrow;
        }
        final retryAfterRaw = e.response?.headers.value('retry-after');
        final retryAfterSec = int.tryParse(retryAfterRaw ?? '');
        final delaySec = retryAfterSec != null
            ? retryAfterSec.clamp(1, 15)
            : (1 << attempt).clamp(1, 12);
        final delay = Duration(seconds: delaySec);
        final nextUntil = DateTime.now().add(delay);
        if (_rateLimitUntil == null || nextUntil.isAfter(_rateLimitUntil!)) {
          _rateLimitUntil = nextUntil;
        }
        log.i('HTTP $status on download, backing off ${delaySec}s (attempt ${attempt + 1}/$maxRetries)');
        await Future.delayed(delay);
        if (cancelToken.isCancelled) {
          throw DioException.requestCancelled(
            requestOptions: RequestOptions(path: url),
            reason: 'Canceled',
          );
        }
      }
    }
  }

  Future<(String, int)> _downloadHls({
    required _QueuedDownloadTask task,
    required StreamSource source,
    required Directory epDir,
    required CancelToken cancelToken,
  }) async {
    final headers = source.headers.isEmpty ? null : source.headers;

    // 1. Fetch initial playlist
    final masterResp = await _dio.get<String>(
      source.url,
      cancelToken: cancelToken,
      options: Options(headers: headers, responseType: ResponseType.plain),
    );
    final masterContent = masterResp.data ?? '';
    final masterUri = Uri.parse(source.url);

    // 2. If master playlist, pick best matching quality variant (and audio track if demuxed)
    final variant = _pickHlsVariant(
      masterContent: masterContent,
      baseUri: masterUri,
      preferredQuality: task.preferredQuality ?? _prefs.downloadQuality,
    );

    final String mediaContent;
    final Uri mediaBaseUri;
    if (variant != null) {
      final mediaResp = await _dio.get<String>(
        variant.uri.toString(),
        cancelToken: cancelToken,
        options: Options(headers: headers, responseType: ResponseType.plain),
      );
      mediaContent = mediaResp.data ?? '';
      mediaBaseUri = variant.uri;
    } else {
      mediaContent = masterContent;
      mediaBaseUri = masterUri;
    }

    if (variant != null) {
      final cacheKey = _streamAudioCacheKey(
        animeId: task.anime.id,
        preferredProviderId: task.preferredProviderId,
        audio: task.audio,
      );
      if (!_streamAudioProbeCache.containsKey(cacheKey)) {
        final allTracks = _pickHlsAudioTracks(
          masterContent: masterContent,
          baseUri: masterUri,
          audioGroupId: variant.audioGroupId,
          preferredStreamAudio: _prefs.getPreferredStreamAudio(task.anime.id),
        );
        _streamAudioProbeCache[cacheKey] = allTracks
            .map((t) => (name: t.name, language: t.language, isDefault: t.isDefault))
            .toList();
      }
    }

    final savedDownloadAudios =
        _prefs.getPreferredDownloadStreamAudios(task.anime.id);
    final effectiveLanguagePref = task.audio == 'sub'
        ? SharedPreferencesService.originalLanguageForCountry(
            task.anime.countryOfOrigin,
          )
        : _prefs.preferredDubLanguage;
    final audioTracks = variant != null
        ? _pickHlsAudioTracks(
            masterContent: masterContent,
            baseUri: masterUri,
            audioGroupId: variant.audioGroupId,
            preferredStreamAudio: _prefs.getPreferredStreamAudio(task.anime.id),
            preferredLanguage: effectiveLanguagePref,
            selectedStreamAudios: task.selectedStreamAudios ?? savedDownloadAudios,
          )
        : const <({Uri uri, String name, String? language, bool isDefault})>[];

    final audioPayloads =
        <({String name, String? language, bool isDefault, Uri baseUri, String content})>[];
    if (audioTracks.isNotEmpty) {
      final fetched = await Future.wait(
        audioTracks.map((t) async {
          final resp = await _dio.get<String>(
            t.uri.toString(),
            cancelToken: cancelToken,
            options: Options(headers: headers, responseType: ResponseType.plain),
          );
          return (
            name: t.name,
            language: t.language,
            isDefault: t.isDefault,
            baseUri: t.uri,
            content: resp.data ?? '',
          );
        }),
      );
      for (final item in fetched) {
        if (item.content.isNotEmpty) {
          audioPayloads.add(item);
        }
      }
    }

    // 3. Parse lines & build download jobs + rewritten local playlists
    final jobs = <({Uri remote, File local, bool isVideo})>[];
    final hasSeparateAudio = audioPayloads.isNotEmpty;

    final videoLines = _collectMediaPlaylistJobs(
      playlistContent: mediaContent,
      baseUri: mediaBaseUri,
      epDir: epDir,
      prefix: hasSeparateAudio ? 'v_' : '',
      isVideo: true,
      jobs: jobs,
    );

    final audioPlaylists = <({String fileName, String name, String? language, bool isDefault, List<String> lines})>[];
    for (var i = 0; i < audioPayloads.length; i++) {
      final a = audioPayloads[i];
      final aLines = _collectMediaPlaylistJobs(
        playlistContent: a.content,
        baseUri: a.baseUri,
        epDir: epDir,
        prefix: 'a${i}_',
        isVideo: false,
        jobs: jobs,
      );
      audioPlaylists.add((
        fileName: 'audio_$i.m3u8',
        name: a.name,
        language: a.language,
        isDefault: a.isDefault,
        lines: aLines,
      ));
    }

    if (jobs.isEmpty) {
      throw Exception('Empty HLS playlist');
    }

    // 4. Download segments concurrently
    int completedCount = 0;
    int totalDownloadedBytes = 0;
    int videoCompletedCount = 0;
    int videoDownloadedBytes = 0;
    int audioCompletedCount = 0;
    int audioDownloadedBytes = 0;
    final totalSegments = jobs.length;
    final videoTotalCount = jobs.where((j) => j.isVideo).length;
    final audioTotalCount = totalSegments - videoTotalCount;
    final minVideoSamples = (videoTotalCount * 0.1).ceil().clamp(3, 12);
    final minAudioSamples = (audioTotalCount * 0.1).ceil().clamp(3, 12);
    int estimatedVideoTotal = 0;
    int estimatedAudioTotal = 0;
    DateTime lastDbTick = DateTime.now();

    // Count already-downloaded segments for resume
    final pendingJobs = <({Uri remote, File local, bool isVideo})>[];
    for (final job in jobs) {
      if (await job.local.exists() && await job.local.length() > 0) {
        final len = await job.local.length();
        completedCount++;
        totalDownloadedBytes += len;
        if (job.isVideo) {
          videoCompletedCount++;
          videoDownloadedBytes += len;
        } else {
          audioCompletedCount++;
          audioDownloadedBytes += len;
        }
      } else {
        pendingJobs.add(job);
      }
    }

    if (totalSegments > 0) {
      _setProgress(task.key, completedCount / totalSegments, task: task);
    }

    int cursor = 0;
    const concurrency = 3;

    Future<void> worker() async {
      while (true) {
        if (cancelToken.isCancelled) return;
        final idx = cursor++;
        if (idx >= pendingJobs.length) return;
        final job = pendingJobs[idx];

        final tempFile = File('${job.local.path}.part');
        final resp = await _getWithRetry<List<int>>(
          job.remote.toString(),
          cancelToken: cancelToken,
          options: Options(
            headers: headers,
            responseType: ResponseType.bytes,
          ),
        );
        final bytes = resp.data ?? const <int>[];
        await tempFile.writeAsBytes(bytes, flush: false);
        await tempFile.rename(job.local.path);

        completedCount++;
        totalDownloadedBytes += bytes.length;
        if (job.isVideo) {
          videoCompletedCount++;
          videoDownloadedBytes += bytes.length;
        } else {
          audioCompletedCount++;
          audioDownloadedBytes += bytes.length;
        }
        final frac = completedCount / totalSegments;
        _setProgress(task.key, frac, task: task);

        if (videoTotalCount > 0) {
          if (videoCompletedCount == videoTotalCount) {
            estimatedVideoTotal = videoDownloadedBytes;
          } else if (videoCompletedCount >= minVideoSamples) {
            if (estimatedVideoTotal == 0) {
              estimatedVideoTotal =
                  ((videoDownloadedBytes / videoCompletedCount) *
                          videoTotalCount)
                      .round();
            } else if (videoDownloadedBytes > estimatedVideoTotal) {
              final remaining = videoTotalCount - videoCompletedCount;
              final avg = videoDownloadedBytes / videoCompletedCount;
              estimatedVideoTotal =
                  videoDownloadedBytes + (avg * remaining).round();
            }
          }
        }

        if (audioTotalCount > 0) {
          if (audioCompletedCount == audioTotalCount) {
            estimatedAudioTotal = audioDownloadedBytes;
          } else if (audioCompletedCount >= minAudioSamples) {
            if (estimatedAudioTotal == 0) {
              estimatedAudioTotal =
                  ((audioDownloadedBytes / audioCompletedCount) *
                          audioTotalCount)
                      .round();
            } else if (audioDownloadedBytes > estimatedAudioTotal) {
              final remaining = audioTotalCount - audioCompletedCount;
              final avg = audioDownloadedBytes / audioCompletedCount;
              estimatedAudioTotal =
                  audioDownloadedBytes + (avg * remaining).round();
            }
          } else if (estimatedVideoTotal > 0 && estimatedAudioTotal == 0) {
            // Conservative initial audio estimate (~7% of video per audio track)
            estimatedAudioTotal =
                (estimatedVideoTotal * 0.07 * audioPlaylists.length).round();
          }
        }

        final stabilizedTotalBytes = completedCount == totalSegments
            ? totalDownloadedBytes
            : (estimatedVideoTotal > 0
                  ? estimatedVideoTotal + estimatedAudioTotal
                  : 0);
        final now = DateTime.now();
        if (now.difference(lastDbTick).inMilliseconds >= 600 ||
            completedCount == totalSegments) {
          lastDbTick = now;
          unawaited(
            _repo.updateProgress(
              animeId: task.anime.id,
              episodeNumber: task.episodeNumber,
              audio: task.audio,
              downloadedBytes: totalDownloadedBytes,
              totalBytes: stabilizedTotalBytes,
            ),
          );
        }
      }
    }

    await Future.wait(
      List.generate(
        pendingJobs.length < concurrency ? pendingJobs.length : concurrency,
        (_) => worker(),
      ),
    );

    if (cancelToken.isCancelled) {
      throw DioException.requestCancelled(
        requestOptions: RequestOptions(path: source.url),
        reason: 'Canceled',
      );
    }

    // 5. Write local index.m3u8 (plus video.m3u8 & audio_*.m3u8 if demuxed)
    final localM3u8 = File('${epDir.path}${Platform.pathSeparator}index.m3u8');
    if (hasSeparateAudio && audioPlaylists.isNotEmpty) {
      final videoM3u8 = File('${epDir.path}${Platform.pathSeparator}video.m3u8');
      await videoM3u8.writeAsString(videoLines.join('\n'));

      final masterLines = <String>['#EXTM3U'];
      for (final audio in audioPlaylists) {
        final audioM3u8 = File(
          '${epDir.path}${Platform.pathSeparator}${audio.fileName}',
        );
        await audioM3u8.writeAsString(audio.lines.join('\n'));

        final langAttr = audio.language != null
            ? ',LANGUAGE="${audio.language}"'
            : '';
        final defaultFlag = audio.isDefault ? 'YES' : 'NO';
        masterLines.add(
          '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="${audio.name}"$langAttr,DEFAULT=$defaultFlag,AUTOSELECT=YES,URI="${audio.fileName}"',
        );
      }

      final resAttr = variant!.resolution != null
          ? ',RESOLUTION=${variant.resolution}'
          : '';
      masterLines.add(
        '#EXT-X-STREAM-INF:BANDWIDTH=${variant.bandwidth > 0 ? variant.bandwidth : 1000000}$resAttr,AUDIO="audio"',
      );
      masterLines.add('video.m3u8');
      await localM3u8.writeAsString(masterLines.join('\n'));
    } else {
      await localM3u8.writeAsString(videoLines.join('\n'));
    }
    _localAudioTracksCache.remove(localM3u8.path);
    return (localM3u8.path, totalDownloadedBytes);
  }

  List<String> _collectMediaPlaylistJobs({
    required String playlistContent,
    required Uri baseUri,
    required Directory epDir,
    required String prefix,
    required bool isVideo,
    required List<({Uri remote, File local, bool isVideo})> jobs,
  }) {
    final lines = const LineSplitter().convert(playlistContent);
    final rewrittenLines = <String>[];
    int segIndex = 0;
    int keyIndex = 0;
    int mapIndex = 0;
    final uriAttrRegex = RegExp(r'URI="([^"]+)"');

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      if (line.startsWith('#EXT-X-KEY:')) {
        final match = uriAttrRegex.firstMatch(line);
        if (match != null) {
          final remoteKey = baseUri.resolve(match.group(1)!);
          final localName = '${prefix}key_${keyIndex++}.key';
          final localFile = File(
            '${epDir.path}${Platform.pathSeparator}$localName',
          );
          jobs.add((remote: remoteKey, local: localFile, isVideo: isVideo));
          rewrittenLines.add(line.replaceFirst(match.group(1)!, localName));
        } else {
          rewrittenLines.add(line);
        }
      } else if (line.startsWith('#EXT-X-MAP:')) {
        final match = uriAttrRegex.firstMatch(line);
        if (match != null) {
          final remoteMap = baseUri.resolve(match.group(1)!);
          final localName = '${prefix}init_${mapIndex++}.mp4';
          final localFile = File(
            '${epDir.path}${Platform.pathSeparator}$localName',
          );
          jobs.add((remote: remoteMap, local: localFile, isVideo: isVideo));
          rewrittenLines.add(line.replaceFirst(match.group(1)!, localName));
        } else {
          rewrittenLines.add(line);
        }
      } else if (line.startsWith('#')) {
        rewrittenLines.add(line);
      } else {
        final remoteSeg = baseUri.resolve(line);
        final pathLower = remoteSeg.path.toLowerCase();
        final ext = pathLower.endsWith('.m4s')
            ? 'm4s'
            : pathLower.endsWith('.aac')
            ? 'aac'
            : pathLower.endsWith('.mp4')
            ? 'mp4'
            : 'ts';
        final localName =
            '${prefix}seg_${segIndex.toString().padLeft(5, '0')}.$ext';
        segIndex++;
        final localFile = File(
          '${epDir.path}${Platform.pathSeparator}$localName',
        );
        jobs.add((remote: remoteSeg, local: localFile, isVideo: isVideo));
        rewrittenLines.add(localName);
      }
    }
    return rewrittenLines;
  }

  ({Uri uri, int height, int bandwidth, String? resolution, String? audioGroupId})?
      _pickHlsVariant({
    required String masterContent,
    required Uri baseUri,
    required String preferredQuality,
  }) {
    if (!masterContent.contains('#EXT-X-STREAM-INF')) return null;
    final lines = const LineSplitter().convert(masterContent);
    final variants =
        <({
          Uri uri,
          int height,
          int bandwidth,
          String? resolution,
          String? audioGroupId,
        })>[];
    final resRegex = RegExp(r'RESOLUTION=(\d+x(\d+))');
    final bwRegex = RegExp(r'BANDWIDTH=(\d+)');
    final audioRegex = RegExp(r'AUDIO="([^"]+)"');

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (!line.startsWith('#EXT-X-STREAM-INF')) continue;
      final nextIdx = i + 1;
      if (nextIdx >= lines.length) break;
      final urlLine = lines[nextIdx].trim();
      if (urlLine.isEmpty || urlLine.startsWith('#')) continue;

      final resMatch = resRegex.firstMatch(line);
      final res = resMatch?.group(1);
      final h = int.tryParse(resMatch?.group(2) ?? '') ?? 0;
      final bw = int.tryParse(bwRegex.firstMatch(line)?.group(1) ?? '') ?? 0;
      final audioGroupId = audioRegex.firstMatch(line)?.group(1);
      variants.add((
        uri: baseUri.resolve(urlLine),
        height: h,
        bandwidth: bw,
        resolution: res,
        audioGroupId: audioGroupId,
      ));
    }

    if (variants.isEmpty) return null;
    variants.sort((a, b) {
      final hCmp = b.height.compareTo(a.height);
      if (hCmp != 0) return hCmp;
      return b.bandwidth.compareTo(a.bandwidth);
    });

    final targetHeight = int.tryParse(
      preferredQuality.replaceAll(RegExp(r'[^0-9]'), ''),
    );
    if (targetHeight == null || preferredQuality.toLowerCase() == 'auto') {
      return variants.first;
    }

    // Pick closest variant at or below targetHeight, else lowest available
    for (final v in variants) {
      if (v.height > 0 && v.height <= targetHeight) {
        return v;
      }
    }
    return variants.last;
  }

  List<({Uri uri, String name, String? language, bool isDefault})>
      _pickHlsAudioTracks({
    required String masterContent,
    required Uri baseUri,
    String? audioGroupId,
    String? preferredStreamAudio,
    String? preferredLanguage,
    List<String>? selectedStreamAudios,
  }) {
    if (!masterContent.contains('#EXT-X-MEDIA')) return const [];
    final lines = const LineSplitter().convert(masterContent);
    final tracks =
        <({
          Uri uri,
          String groupId,
          String name,
          String? language,
          bool isDefault,
          bool isAutoSelect,
        })>[];

    final typeRegex = RegExp(r'TYPE=([A-Z-]+)');
    final groupRegex = RegExp(r'GROUP-ID="([^"]+)"');
    final nameRegex = RegExp(r'NAME="([^"]+)"');
    final langRegex = RegExp(r'LANGUAGE="([^"]+)"');
    final uriRegex = RegExp(r'URI="([^"]+)"');

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (!line.startsWith('#EXT-X-MEDIA:')) continue;
      if (typeRegex.firstMatch(line)?.group(1) != 'AUDIO') continue;
      final uriStr = uriRegex.firstMatch(line)?.group(1);
      if (uriStr == null || uriStr.isEmpty) continue;

      final groupId = groupRegex.firstMatch(line)?.group(1) ?? '';
      if (audioGroupId != null && groupId != audioGroupId) continue;

      final name = nameRegex.firstMatch(line)?.group(1) ?? 'Audio';
      final lang = langRegex.firstMatch(line)?.group(1);
      final isDefault = line.contains('DEFAULT=YES');
      final isAutoSelect = line.contains('AUTOSELECT=YES');

      tracks.add((
        uri: baseUri.resolve(uriStr),
        groupId: groupId,
        name: name,
        language: lang,
        isDefault: isDefault,
        isAutoSelect: isAutoSelect,
      ));
    }

    if (tracks.isEmpty) return const [];

    var filteredTracks = tracks;
    if (selectedStreamAudios != null && selectedStreamAudios.isNotEmpty) {
      final wanted = selectedStreamAudios
          .map((s) => s.trim().toLowerCase())
          .where((s) => s.isNotEmpty)
          .toSet();
      final matched = tracks.where((t) {
        final n = t.name.trim().toLowerCase();
        final l = t.language?.trim().toLowerCase();
        return wanted.contains(n) || (l != null && wanted.contains(l));
      }).toList();
      if (matched.isNotEmpty) {
        filteredTracks = matched;
      }
    } else if (preferredLanguage != null &&
        preferredLanguage.trim().isNotEmpty &&
        preferredLanguage.trim().toLowerCase() != 'default') {
      final langPref = preferredLanguage.trim().toLowerCase();
      final matched = tracks
          .where(
            (t) => SharedPreferencesService.matchesAudioTrack(
              langPref,
              label: t.name,
              language: t.language,
            ),
          )
          .toList();
      if (matched.isNotEmpty) {
        filteredTracks = matched;
      }
    }

    final pref = preferredStreamAudio?.trim().toLowerCase();
    var defaultIdx = -1;
    if (pref != null && pref.isNotEmpty) {
      defaultIdx = filteredTracks.indexWhere(
        (t) => SharedPreferencesService.matchesAudioTrack(
          pref,
          label: t.name,
          language: t.language,
        ),
      );
    }
    if (defaultIdx == -1 &&
        preferredLanguage != null &&
        preferredLanguage.trim().isNotEmpty &&
        preferredLanguage.trim().toLowerCase() != 'default') {
      final langPref = preferredLanguage.trim().toLowerCase();
      defaultIdx = filteredTracks.indexWhere(
        (t) => SharedPreferencesService.matchesAudioTrack(
          langPref,
          label: t.name,
          language: t.language,
        ),
      );
    }
    if (defaultIdx == -1) {
      defaultIdx = filteredTracks.indexWhere((t) => t.isDefault);
    }
    if (defaultIdx == -1) {
      defaultIdx = filteredTracks.indexWhere((t) => t.isAutoSelect);
    }
    if (defaultIdx == -1) defaultIdx = 0;

    return [
      for (var i = 0; i < filteredTracks.length; i++)
        (
          uri: filteredTracks[i].uri,
          name: filteredTracks[i].name,
          language: filteredTracks[i].language,
          isDefault: i == defaultIdx,
        ),
    ];
  }
}
