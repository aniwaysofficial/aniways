import 'dart:async';
import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:aniways/core/database/app_database.dart';
import 'package:aniways/models/anime_media.dart';
import 'package:aniways/models/collection_status.dart';

/// A single day's watch-time data point for charts and heatmaps.
class DailyActivityPoint {
  const DailyActivityPoint({
    required this.date,
    required this.dateKey,
    required this.duration,
  });

  final DateTime date;
  final String dateKey;
  final Duration duration;
}

/// An anime ranked by actual active watch time and episodes completed.
class TopWatchedAnime {
  const TopWatchedAnime({
    required this.anime,
    required this.watchTime,
    required this.episodesCompleted,
  });

  final AnimeMedia anime;
  final Duration watchTime;
  final int episodesCompleted;
}

/// A genre's share of watch activity.
class GenreStat {
  const GenreStat({
    required this.genre,
    required this.watchTime,
    required this.animeCount,
    required this.share,
  });

  final String genre;
  final Duration watchTime;
  final int animeCount;
  final double share;
}

/// Complete aggregated watch & library statistics snapshot.
class WatchStatsSnapshot {
  const WatchStatsSnapshot({
    required this.totalWatchTime,
    required this.todayWatchTime,
    required this.weekWatchTime,
    required this.previousWeekWatchTime,
    required this.monthWatchTime,
    required this.subWatchTime,
    required this.dubWatchTime,
    required this.completedEpisodesCount,
    required this.startedAnimeCount,
    required this.activeDaysCount,
    required this.currentStreakDays,
    required this.longestStreakDays,
    required this.dailyHistory,
    required this.topAnime,
    required this.topGenres,
    required this.libraryStatusCounts,
    required this.formatCounts,
    required this.averageScore,
  });

  final Duration totalWatchTime;
  final Duration todayWatchTime;
  final Duration weekWatchTime;
  final Duration previousWeekWatchTime;
  final Duration monthWatchTime;
  final Duration subWatchTime;
  final Duration dubWatchTime;
  final int completedEpisodesCount;
  final int startedAnimeCount;
  final int activeDaysCount;
  final int currentStreakDays;
  final int longestStreakDays;

  /// Ordered oldest -> newest covering the last 112 days (16 weeks).
  final List<DailyActivityPoint> dailyHistory;
  final List<TopWatchedAnime> topAnime;
  final List<GenreStat> topGenres;
  final Map<String, int> libraryStatusCounts;
  final Map<String, int> formatCounts;
  final double? averageScore;

  Duration get averageDailyActiveTime {
    if (activeDaysCount <= 0) return Duration.zero;
    return Duration(
      milliseconds: totalWatchTime.inMilliseconds ~/ activeDaysCount,
    );
  }

  /// Percentage change comparing this 7-day window against the previous 7 days.
  /// Returns null when there is no previous-week baseline.
  double? get weekOverWeekChangePercent {
    final prev = previousWeekWatchTime.inMilliseconds;
    if (prev <= 0) return null;
    final curr = weekWatchTime.inMilliseconds;
    return ((curr - prev) / prev) * 100.0;
  }
}

/// Repository for recording active playback duration and aggregating watch stats.
class StatsRepository {
  StatsRepository._internal();
  static final StatsRepository instance = StatsRepository._internal();
  factory StatsRepository() => instance;

  final AppDatabase _db = AppDatabase.instance;

  static String formatDateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Atomically adds [deltaMs] of active playback time for [anime] on today's
  /// local calendar date.
  Future<void> recordWatchTime({
    required AnimeMedia anime,
    required int deltaMs,
    String audio = 'sub',
  }) async {
    if (deltaMs <= 0) return;
    final now = DateTime.now();
    final dateKey = formatDateKey(now);
    final isDub = audio.toLowerCase() == 'dub';

    await _db.transaction(() async {
      await _db.into(_db.animeRecords).insertOnConflictUpdate(
            _animeToCompanion(anime),
          );

      final existing = await (_db.select(_db.dailyWatchStats)
            ..where(
              (t) => t.dateKey.equals(dateKey) & t.animeId.equals(anime.id),
            ))
          .getSingleOrNull();

      final newWatched = (existing?.watchedMs ?? 0) + deltaMs;
      final newSub = (existing?.subWatchedMs ?? 0) + (isDub ? 0 : deltaMs);
      final newDub = (existing?.dubWatchedMs ?? 0) + (isDub ? deltaMs : 0);

      await _db.into(_db.dailyWatchStats).insertOnConflictUpdate(
            DailyWatchStatsCompanion(
              dateKey: Value(dateKey),
              animeId: Value(anime.id),
              watchedMs: Value(newWatched),
              subWatchedMs: Value(newSub),
              dubWatchedMs: Value(newDub),
              updatedAt: Value(now),
            ),
          );
    });
  }

  /// Computes a full [WatchStatsSnapshot] from SQLite.
  Future<WatchStatsSnapshot> loadStats() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final results = await Future.wait([
      _db.select(_db.dailyWatchStats).get(),
      _db.select(_db.episodeProgress).get(),
      _db.select(_db.collectionEntries).get(),
      _db.select(_db.animeRecords).get(),
    ]);

    final statsRows = results[0] as List<DailyWatchStat>;
    final progressRows = results[1] as List<EpisodeProgressData>;
    final collectionRows = results[2] as List<CollectionEntry>;
    final animeRows = results[3] as List<AnimeRecord>;

    final animeMap = <int, AnimeMedia>{
      for (final r in animeRows) r.id: _recordToAnime(r),
    };

    // ── 1. Aggregate daily & per-anime watch time ──────────────────────────
    int totalMs = 0;
    int subMs = 0;
    int dubMs = 0;
    final dailyMsMap = <String, int>{};
    final animeMsMap = <int, int>{};

    for (final row in statsRows) {
      totalMs += row.watchedMs;
      subMs += row.subWatchedMs;
      dubMs += row.dubWatchedMs;
      dailyMsMap.update(
        row.dateKey,
        (v) => v + row.watchedMs,
        ifAbsent: () => row.watchedMs,
      );
      animeMsMap.update(
        row.animeId,
        (v) => v + row.watchedMs,
        ifAbsent: () => row.watchedMs,
      );
    }

    final todayKey = formatDateKey(today);
    final todayMs = dailyMsMap[todayKey] ?? 0;

    int weekMs = 0;
    int prevWeekMs = 0;
    int monthMs = 0;
    for (int i = 0; i < 30; i++) {
      final key = formatDateKey(today.subtract(Duration(days: i)));
      final ms = dailyMsMap[key] ?? 0;
      monthMs += ms;
      if (i < 7) {
        weekMs += ms;
      } else if (i < 14) {
        prevWeekMs += ms;
      }
    }

    // 112 days (16 full weeks) for charts & heatmap
    const historyDays = 112;
    final dailyHistory = List<DailyActivityPoint>.generate(historyDays, (idx) {
      final daysAgo = historyDays - 1 - idx;
      final date = today.subtract(Duration(days: daysAgo));
      final key = formatDateKey(date);
      return DailyActivityPoint(
        date: date,
        dateKey: key,
        duration: Duration(milliseconds: dailyMsMap[key] ?? 0),
      );
    });

    // ── 2. Streaks & active days ───────────────────────────────────────────
    final activeKeys = dailyMsMap.entries
        .where((e) => e.value > 0)
        .map((e) => e.key)
        .toSet();

    int currentStreak = 0;
    DateTime cursor = activeKeys.contains(todayKey)
        ? today
        : today.subtract(const Duration(days: 1));
    while (activeKeys.contains(formatDateKey(cursor))) {
      currentStreak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }

    int longestStreak = 0;
    if (activeKeys.isNotEmpty) {
      final sortedDates = activeKeys
          .map((k) => DateTime.tryParse(k))
          .whereType<DateTime>()
          .toList()
        ..sort();
      int run = 0;
      DateTime? prev;
      for (final d in sortedDates) {
        if (prev != null && d.difference(prev).inDays == 1) {
          run++;
        } else {
          run = 1;
        }
        if (run > longestStreak) longestStreak = run;
        prev = d;
      }
    }

    // ── 3. Episode completion & started anime ──────────────────────────────
    int completedEpisodesCount = 0;
    final epCompletedPerAnime = <int, int>{};
    final startedAnimeIds = <int>{...animeMsMap.keys};

    for (final ep in progressRows) {
      startedAnimeIds.add(ep.animeId);
      if (ep.isCompleted) {
        completedEpisodesCount++;
        epCompletedPerAnime.update(
          ep.animeId,
          (v) => v + 1,
          ifAbsent: () => 1,
        );
      }
    }

    // ── 4. Top Watched Anime ───────────────────────────────────────────────
    final candidateIds = <int>{
      ...animeMsMap.keys,
      ...epCompletedPerAnime.keys,
    }.where((id) => animeMap.containsKey(id)).toList();

    candidateIds.sort((a, b) {
      final msCompare = (animeMsMap[b] ?? 0).compareTo(animeMsMap[a] ?? 0);
      if (msCompare != 0) return msCompare;
      return (epCompletedPerAnime[b] ?? 0).compareTo(
        epCompletedPerAnime[a] ?? 0,
      );
    });

    final topAnime = candidateIds
        .take(8)
        .map(
          (id) => TopWatchedAnime(
            anime: animeMap[id]!,
            watchTime: Duration(milliseconds: animeMsMap[id] ?? 0),
            episodesCompleted: epCompletedPerAnime[id] ?? 0,
          ),
        )
        .where((e) => e.watchTime > Duration.zero || e.episodesCompleted > 0)
        .toList();

    // ── 5. Genre Affinity (weighted by watch time, fallback to episodes) ───
    final genreMs = <String, int>{};
    final genreEpWeight = <String, int>{};
    final genreAnimeSets = <String, Set<int>>{};

    for (final id in candidateIds) {
      final anime = animeMap[id];
      if (anime == null) continue;
      final ms = animeMsMap[id] ?? 0;
      final eps = epCompletedPerAnime[id] ?? 0;
      for (final g in anime.genres) {
        if (g.trim().isEmpty) continue;
        genreMs.update(g, (v) => v + ms, ifAbsent: () => ms);
        genreEpWeight.update(g, (v) => v + eps, ifAbsent: () => eps);
        genreAnimeSets.putIfAbsent(g, () => <int>{}).add(id);
      }
    }

    final useTimeWeight = totalMs > 0;
    final genreEntries = genreAnimeSets.keys.toList()
      ..sort((a, b) {
        if (useTimeWeight) {
          final cmp = (genreMs[b] ?? 0).compareTo(genreMs[a] ?? 0);
          if (cmp != 0) return cmp;
        }
        return (genreEpWeight[b] ?? 0).compareTo(genreEpWeight[a] ?? 0);
      });

    final totalGenreWeight = useTimeWeight
        ? genreMs.values.fold<int>(0, (a, b) => a + b)
        : genreEpWeight.values.fold<int>(0, (a, b) => a + b);

    final topGenres = genreEntries.take(6).map((g) {
      final w = useTimeWeight ? (genreMs[g] ?? 0) : (genreEpWeight[g] ?? 0);
      final share = totalGenreWeight > 0 ? w / totalGenreWeight : 0.0;
      return GenreStat(
        genre: g,
        watchTime: Duration(milliseconds: genreMs[g] ?? 0),
        animeCount: genreAnimeSets[g]?.length ?? 0,
        share: share,
      );
    }).toList();

    // ── 6. Library Status & Format Counts ──────────────────────────────────
    final statusCounts = <String, int>{
      for (final s in CollectionStatus.all) s.id: 0,
    };
    final libraryAnimeIds = <int>{};
    for (final entry in collectionRows) {
      if (statusCounts.containsKey(entry.collectionId)) {
        statusCounts[entry.collectionId] =
            (statusCounts[entry.collectionId] ?? 0) + 1;
      }
      libraryAnimeIds.add(entry.animeId);
    }

    final formatCounts = <String, int>{};
    final scoreIds = <int>{...startedAnimeIds, ...libraryAnimeIds};
    int scoreSum = 0;
    int scoreCount = 0;
    for (final id in scoreIds) {
      final anime = animeMap[id];
      if (anime == null) continue;
      final fmt = (anime.format ?? '').trim();
      if (fmt.isNotEmpty) {
        formatCounts.update(fmt, (v) => v + 1, ifAbsent: () => 1);
      }
      if (anime.averageScore != null && anime.averageScore! > 0) {
        scoreSum += anime.averageScore!;
        scoreCount++;
      }
    }

    return WatchStatsSnapshot(
      totalWatchTime: Duration(milliseconds: totalMs),
      todayWatchTime: Duration(milliseconds: todayMs),
      weekWatchTime: Duration(milliseconds: weekMs),
      previousWeekWatchTime: Duration(milliseconds: prevWeekMs),
      monthWatchTime: Duration(milliseconds: monthMs),
      subWatchTime: Duration(milliseconds: subMs),
      dubWatchTime: Duration(milliseconds: dubMs),
      completedEpisodesCount: completedEpisodesCount,
      startedAnimeCount: startedAnimeIds.length,
      activeDaysCount: activeKeys.length,
      currentStreakDays: currentStreak,
      longestStreakDays: longestStreak,
      dailyHistory: dailyHistory,
      topAnime: topAnime,
      topGenres: topGenres,
      libraryStatusCounts: statusCounts,
      formatCounts: formatCounts,
      averageScore: scoreCount > 0 ? scoreSum / scoreCount : null,
    );
  }

  /// Reactive stream emitting updated [WatchStatsSnapshot] whenever watch stats,
  /// episode progress, or library collections change.
  Stream<WatchStatsSnapshot> watchStats() {
    late StreamController<WatchStatsSnapshot> controller;
    final subs = <StreamSubscription<dynamic>>[];
    Timer? debounce;

    Future<void> emit() async {
      try {
        final snapshot = await loadStats();
        if (!controller.isClosed) {
          controller.add(snapshot);
        }
      } catch (e, st) {
        if (!controller.isClosed) {
          controller.addError(e, st);
        }
      }
    }

    void scheduleEmit() {
      debounce?.cancel();
      debounce = Timer(const Duration(milliseconds: 120), emit);
    }

    controller = StreamController<WatchStatsSnapshot>.broadcast(
      onListen: () {
        emit();
        subs.add(_db.select(_db.dailyWatchStats).watch().listen((_) {
          scheduleEmit();
        }));
        subs.add(_db.select(_db.episodeProgress).watch().listen((_) {
          scheduleEmit();
        }));
        subs.add(_db.select(_db.collectionEntries).watch().listen((_) {
          scheduleEmit();
        }));
      },
      onCancel: () {
        debounce?.cancel();
        for (final s in subs) {
          s.cancel();
        }
        subs.clear();
      },
    );

    return controller.stream;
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

