import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:aniways/core/database/app_database.dart';
import 'package:aniways/models/anime_media.dart';

abstract final class DownloadStatus {
  static const String queued = 'queued';
  static const String downloading = 'downloading';
  static const String paused = 'paused';
  static const String completed = 'completed';
  static const String failed = 'failed';
}

class DownloadedSubtitle {
  const DownloadedSubtitle({
    required this.localPath,
    required this.label,
    required this.srclang,
    this.isDefault = false,
  });

  final String localPath;
  final String label;
  final String srclang;
  final bool isDefault;

  Map<String, dynamic> toJson() => {
        'localPath': localPath,
        'label': label,
        'srclang': srclang,
        'isDefault': isDefault,
      };

  factory DownloadedSubtitle.fromJson(Map<String, dynamic> json) {
    return DownloadedSubtitle(
      localPath: json['localPath']?.toString() ?? '',
      label: json['label']?.toString() ?? 'Unknown',
      srclang: json['srclang']?.toString() ?? 'en',
      isDefault: json['isDefault'] == true,
    );
  }
}

class DownloadItem {
  const DownloadItem({
    required this.anime,
    required this.episode,
  });

  final AnimeMedia anime;
  final DownloadedEpisode episode;

  double get progress {
    if (episode.status == DownloadStatus.completed) return 1.0;
    if (episode.totalBytes <= 0) return 0.0;
    return (episode.downloadedBytes / episode.totalBytes).clamp(0.0, 1.0);
  }

  List<DownloadedSubtitle> get subtitles {
    try {
      final decoded = json.decode(episode.subtitlesJson);
      if (decoded is List) {
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(DownloadedSubtitle.fromJson)
            .where((s) => s.localPath.isNotEmpty)
            .toList();
      }
    } catch (_) {}
    return const [];
  }
}

class DownloadRepository {
  DownloadRepository._internal();
  static final DownloadRepository instance = DownloadRepository._internal();
  factory DownloadRepository() => instance;

  final AppDatabase _db = AppDatabase.instance;

  Future<void> ensureAnimeRecord(AnimeMedia anime) async {
    await _db.into(_db.animeRecords).insertOnConflictUpdate(
          _animeToCompanion(anime),
        );
  }

  Future<void> upsertDownload(DownloadedEpisodesCompanion entry) async {
    await _db.into(_db.downloadedEpisodes).insertOnConflictUpdate(entry);
  }

  Future<void> updateProgress({
    required int animeId,
    required int episodeNumber,
    required String audio,
    required int downloadedBytes,
    required int totalBytes,
  }) async {
    await (_db.update(_db.downloadedEpisodes)
          ..where((t) =>
              t.animeId.equals(animeId) &
              t.episodeNumber.equals(episodeNumber) &
              t.audio.equals(audio)))
        .write(
      DownloadedEpisodesCompanion(
        downloadedBytes: Value(downloadedBytes),
        totalBytes: Value(totalBytes),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> updateStatus({
    required int animeId,
    required int episodeNumber,
    required String audio,
    required String status,
    String? errorMessage,
  }) async {
    await (_db.update(_db.downloadedEpisodes)
          ..where((t) =>
              t.animeId.equals(animeId) &
              t.episodeNumber.equals(episodeNumber) &
              t.audio.equals(audio)))
        .write(
      DownloadedEpisodesCompanion(
        status: Value(status),
        errorMessage: Value(errorMessage),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<DownloadedEpisode?> getDownload(
    int animeId,
    int episodeNumber,
    String audio,
  ) {
    return (_db.select(_db.downloadedEpisodes)
          ..where((t) =>
              t.animeId.equals(animeId) &
              t.episodeNumber.equals(episodeNumber) &
              t.audio.equals(audio)))
        .getSingleOrNull();
  }

  Future<DownloadedEpisode?> getCompletedDownload(
    int animeId,
    int episodeNumber,
    String audio,
  ) {
    return (_db.select(_db.downloadedEpisodes)
          ..where((t) =>
              t.animeId.equals(animeId) &
              t.episodeNumber.equals(episodeNumber) &
              t.audio.equals(audio) &
              t.status.equals(DownloadStatus.completed)))
        .getSingleOrNull();
  }

  Future<List<DownloadedEpisode>> getPendingOrActiveDownloads() {
    return (_db.select(_db.downloadedEpisodes)
          ..where((t) =>
              t.status.equals(DownloadStatus.queued) |
              t.status.equals(DownloadStatus.downloading))
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
  }

  Stream<List<DownloadItem>> watchAllDownloads() {
    final query = (_db.select(_db.downloadedEpisodes)
          ..orderBy([
            (t) => OrderingTerm.desc(t.updatedAt),
            (t) => OrderingTerm.asc(t.episodeNumber),
          ]))
        .join([
      innerJoin(
        _db.animeRecords,
        _db.animeRecords.id.equalsExp(_db.downloadedEpisodes.animeId),
      ),
    ]);

    return query.watch().map((rows) {
      return rows.map((row) {
        return DownloadItem(
          anime: _recordToAnime(row.readTable(_db.animeRecords)),
          episode: row.readTable(_db.downloadedEpisodes),
        );
      }).toList();
    });
  }

  Stream<Map<int, DownloadedEpisode>> watchAnimeDownloads(
    int animeId, {
    String? audio,
  }) {
    final query = _db.select(_db.downloadedEpisodes)
      ..where((t) {
        final base = t.animeId.equals(animeId);
        if (audio != null) return base & t.audio.equals(audio);
        return base;
      });

    return query.watch().map((rows) {
      return {for (final r in rows) r.episodeNumber: r};
    });
  }

  /// Watches all downloads for [animeId] grouped by episode number and audio (`sub`/`dub`).
  Stream<Map<int, Map<String, DownloadedEpisode>>> watchAnimeAllDownloads(
    int animeId,
  ) {
    final query = _db.select(_db.downloadedEpisodes)
      ..where((t) => t.animeId.equals(animeId));

    return query.watch().map((rows) {
      final result = <int, Map<String, DownloadedEpisode>>{};
      for (final r in rows) {
        result.putIfAbsent(r.episodeNumber, () => {})[r.audio] = r;
      }
      return result;
    });
  }

  Future<void> deleteDownload(
    int animeId,
    int episodeNumber,
    String audio,
  ) async {
    await (_db.delete(_db.downloadedEpisodes)
          ..where((t) =>
              t.animeId.equals(animeId) &
              t.episodeNumber.equals(episodeNumber) &
              t.audio.equals(audio)))
        .go();
  }

  Future<List<DownloadedEpisode>> getAnimeDownloadRows(int animeId) {
    return (_db.select(_db.downloadedEpisodes)
          ..where((t) => t.animeId.equals(animeId)))
        .get();
  }

  Future<void> deleteAnimeDownloads(int animeId) async {
    await (_db.delete(_db.downloadedEpisodes)
          ..where((t) => t.animeId.equals(animeId)))
        .go();
  }

  static AnimeRecordsCompanion _animeToCompanion(AnimeMedia anime) {
    return AnimeRecordsCompanion.insert(
      id: Value(anime.id),
      malId: Value(anime.idMal),
      title: anime.title,
      romajiTitle: Value(anime.romajiTitle),
      englishTitle: Value(anime.englishTitle),
      coverUrl: Value(anime.coverUrl),
      bannerUrl: Value(anime.bannerUrl),
      coverColor: Value(anime.coverColor),
      format: Value(anime.format),
      status: Value(anime.status),
      totalEpisodes: Value(anime.episodes),
      averageScore: Value(anime.averageScore),
      genres: Value(json.encode(anime.genres)),
      updatedAt: Value(DateTime.now()),
    );
  }

  static AnimeMedia _recordToAnime(AnimeRecord record) {
    List<String> parsedGenres = const [];
    try {
      final decoded = json.decode(record.genres);
      if (decoded is List) {
        parsedGenres = decoded.map((e) => e.toString()).toList();
      }
    } catch (_) {}

    return AnimeMedia(
      id: record.id,
      idMal: record.malId,
      romajiTitle: record.romajiTitle ?? record.title,
      englishTitle: record.englishTitle,
      coverUrl: record.coverUrl,
      bannerUrl: record.bannerUrl,
      coverColor: record.coverColor,
      format: record.format,
      status: record.status,
      episodes: record.totalEpisodes,
      averageScore: record.averageScore,
      genres: parsedGenres,
    );
  }
}

