import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:aniways/core/database/app_database.dart';
import 'package:aniways/core/network/extractor_service.dart';

/// Persists fetched AniList details and provider episode lists in Drift
/// for instant loading and full offline browsing.
class OfflineCacheRepository {
  OfflineCacheRepository._internal();
  static final OfflineCacheRepository instance =
      OfflineCacheRepository._internal();
  factory OfflineCacheRepository() => instance;

  final AppDatabase _db = AppDatabase.instance;

  Future<void> saveAnimeDetails(
    int animeId,
    Map<String, dynamic> rawDetails,
  ) async {
    try {
      await _db.into(_db.cachedAnimeDetails).insertOnConflictUpdate(
            CachedAnimeDetailsCompanion.insert(
              animeId: Value(animeId),
              detailsJson: json.encode(rawDetails),
              updatedAt: Value(DateTime.now()),
            ),
          );
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> getAnimeDetails(int animeId) async {
    try {
      final row = await (_db.select(_db.cachedAnimeDetails)
            ..where((t) => t.animeId.equals(animeId)))
          .getSingleOrNull();
      if (row == null || row.detailsJson.isEmpty) return null;
      final decoded = json.decode(row.detailsJson);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return null;
  }

  Future<void> saveProviderEpisodes(
    int animeId,
    ProviderEpisodes episodes,
  ) async {
    try {
      final payload = json.encode({
        'sub': episodes.sub.map((e) => e.toJson()).toList(),
        'dub': episodes.dub.map((e) => e.toJson()).toList(),
      });
      await _db.into(_db.cachedProviderEpisodes).insertOnConflictUpdate(
            CachedProviderEpisodesCompanion.insert(
              animeId: animeId,
              providerId: episodes.providerId,
              providerTitle: Value(episodes.providerTitle),
              matchScore: Value(episodes.matchScore),
              episodesJson: payload,
              updatedAt: Value(DateTime.now()),
            ),
          );
    } catch (_) {}
  }

  Future<List<ProviderEpisodes>> getProviderEpisodes(
    int animeId, {
    String? preferredProviderId,
  }) async {
    try {
      final rows = await (_db.select(_db.cachedProviderEpisodes)
            ..where((t) => t.animeId.equals(animeId))
            ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
          .get();

      final list = <ProviderEpisodes>[];
      for (final row in rows) {
        try {
          final decoded = json.decode(row.episodesJson);
          if (decoded is! Map<String, dynamic>) continue;
          final subRaw = (decoded['sub'] as List?) ?? const [];
          final dubRaw = (decoded['dub'] as List?) ?? const [];
          final sub = subRaw
              .whereType<Map>()
              .map((m) => EpisodeItem.fromJson(
                    Map<String, dynamic>.from(m),
                    StreamAudio.sub,
                  ))
              .toList();
          final dub = dubRaw
              .whereType<Map>()
              .map((m) => EpisodeItem.fromJson(
                    Map<String, dynamic>.from(m),
                    StreamAudio.dub,
                  ))
              .toList();
          if (sub.isEmpty && dub.isEmpty) continue;
          list.add(
            ProviderEpisodes(
              providerId: row.providerId,
              providerTitle: row.providerTitle,
              matchScore: row.matchScore,
              sub: sub,
              dub: dub,
            ),
          );
        } catch (_) {}
      }

      if (preferredProviderId != null && list.length > 1) {
        final idx = list.indexWhere((p) => p.providerId == preferredProviderId);
        if (idx > 0) {
          final preferred = list.removeAt(idx);
          list.insert(0, preferred);
        }
      }

      return list;
    } catch (_) {
      return const [];
    }
  }
}

