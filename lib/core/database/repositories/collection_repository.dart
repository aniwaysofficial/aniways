import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:drift/drift.dart';
import 'package:aniways/core/database/app_database.dart';
import 'package:aniways/core/database/repositories/subscription_repository.dart';
import 'package:aniways/core/storage/shared_preferences_service.dart';
import 'package:aniways/models/anime_media.dart';
import 'package:aniways/models/collection_status.dart';

class CollectionRepository {
  CollectionRepository._internal() {
    _initFavoritesCache();
  }
  static final CollectionRepository instance = CollectionRepository._internal();
  factory CollectionRepository() => instance;

  final AppDatabase _db = AppDatabase.instance;

  static String get favoritesId => CollectionStatus.favorites.id;
  static final List<String> statusCollectionIds =
      CollectionStatus.watchStatuses.map((s) => s.id).toList(growable: false);

  /// In-memory cache of all favorite anime IDs, kept live via a single database stream.
  final ValueNotifier<Set<int>> favoritesNotifier = ValueNotifier<Set<int>>({});
  StreamSubscription<List<CollectionEntry>>? _favoritesSub;

  void _initFavoritesCache() {
    _favoritesSub ??= (_db.select(_db.collectionEntries)
          ..where((t) => t.collectionId.equals(favoritesId)))
        .watch()
        .listen((entries) {
      favoritesNotifier.value = entries.map((e) => e.animeId).toSet();
    });
  }

  /// Instant, synchronous in-memory favorite check ($O(1)$) with zero SQLite query latency.
  bool isFavoriteSync(int animeId) {
    if (_favoritesSub == null) _initFavoritesCache();
    return favoritesNotifier.value.contains(animeId);
  }

  /// Checks if an anime is in the favorites list.
  Future<bool> isFavorite(int animeId) async {
    final entry = await (_db.select(_db.collectionEntries)
          ..where((t) =>
              t.collectionId.equals(favoritesId) &
              t.animeId.equals(animeId)))
        .getSingleOrNull();
    return entry != null;
  }

  /// Live reactive stream of whether an anime is favorite.
  Stream<bool> watchIsFavorite(int animeId) {
    return (_db.select(_db.collectionEntries)
          ..where((t) =>
              t.collectionId.equals(favoritesId) &
              t.animeId.equals(animeId)))
        .watchSingleOrNull()
        .map((entry) => entry != null);
  }

  /// Toggles favorite status for an anime. Returns true if added, false if removed.
  Future<bool> toggleFavorite(AnimeMedia anime) async {
    final isFav = await isFavorite(anime.id);

    if (isFav) {
      await (_db.delete(_db.collectionEntries)
            ..where((t) =>
                t.collectionId.equals(favoritesId) &
                t.animeId.equals(anime.id)))
          .go();
      return false;
    } else {
      await _db.transaction(() async {
        // Ensure anime record exists
        await _db.into(_db.animeRecords).insertOnConflictUpdate(
              _animeToCompanion(anime),
            );

        await _db.into(_db.collectionEntries).insertOnConflictUpdate(
              CollectionEntriesCompanion.insert(
                collectionId: favoritesId,
                animeId: anime.id,
                addedAt: Value(DateTime.now()),
              ),
            );
      });
      return true;
    }
  }

  /// Sets the primary watch status of an anime (e.g. 'watching', 'plan_to_watch').
  /// Mutually excludes other status categories so an anime has only one active status.
  Future<void> setAnimeStatus(AnimeMedia anime, String? newStatusCollectionId) async {
    await _db.transaction(() async {
      await _db.into(_db.animeRecords).insertOnConflictUpdate(
            _animeToCompanion(anime),
          );

      // Remove from existing status collections
      await (_db.delete(_db.collectionEntries)
            ..where((t) =>
                t.animeId.equals(anime.id) &
                t.collectionId.isIn(statusCollectionIds)))
          .go();

      // If a new status is chosen, insert it
      if (newStatusCollectionId != null &&
          statusCollectionIds.contains(newStatusCollectionId)) {
        await _db.into(_db.collectionEntries).insertOnConflictUpdate(
              CollectionEntriesCompanion.insert(
                collectionId: newStatusCollectionId,
                animeId: anime.id,
                addedAt: Value(DateTime.now()),
              ),
            );
      }
    });

    // Auto-manage episode release notifications based on watch status
    try {
      if (newStatusCollectionId == 'watching') {
        if (SharedPreferencesService().notificationAutoSubscribeWatching) {
          if (SubscriptionRepository.instance.canSubscribe(anime)) {
            await SubscriptionRepository.instance.subscribe(anime);
          }
        }
      } else if (newStatusCollectionId == 'completed' ||
          newStatusCollectionId == 'dropped' ||
          newStatusCollectionId == null) {
        await SubscriptionRepository.instance.unsubscribe(anime.id);
      }
    } catch (_) {}
  }

  /// Gets the current watch status of an anime, or null if none is set.
  Future<String?> getAnimeStatus(int animeId) async {
    final entry = await (_db.select(_db.collectionEntries)
          ..where((t) =>
              t.animeId.equals(animeId) &
              t.collectionId.isIn(statusCollectionIds)))
        .getSingleOrNull();

    return entry?.collectionId;
  }

  /// Live reactive stream of the anime's current watch status.
  Stream<String?> watchAnimeStatus(int animeId) {
    return (_db.select(_db.collectionEntries)
          ..where((t) =>
              t.animeId.equals(animeId) &
              t.collectionId.isIn(statusCollectionIds)))
        .watchSingleOrNull()
        .map((entry) => entry?.collectionId);
  }

  /// Live reactive stream of all anime in a specific collection, ordered newest first.
  Stream<List<AnimeMedia>> watchCollection(String collectionId) {
    final query = (_db.select(_db.collectionEntries)
          ..where((t) => t.collectionId.equals(collectionId))
          ..orderBy([(t) => OrderingTerm.desc(t.addedAt)]))
        .join([
      innerJoin(
        _db.animeRecords,
        _db.animeRecords.id.equalsExp(_db.collectionEntries.animeId),
      ),
    ]);

    return query.watch().map((rows) {
      return rows.map((row) {
        final record = row.readTable(_db.animeRecords);
        return _recordToAnime(record);
      }).toList();
    });
  }

  /// Gets all anime IDs in a specific collection, ordered newest first.
  Future<List<int>> getCollectionAnimeIds(String collectionId) async {
    final query = _db.select(_db.collectionEntries)
      ..where((t) => t.collectionId.equals(collectionId))
      ..orderBy([(t) => OrderingTerm.desc(t.addedAt)]);
    final entries = await query.get();
    return entries.map((e) => e.animeId).toList();
  }

  /// Live reactive stream of all anime IDs in a specific collection.
  Stream<Set<int>> watchCollectionAnimeIds(String collectionId) {
    final query = _db.select(_db.collectionEntries)
      ..where((t) => t.collectionId.equals(collectionId));
    return query.watch().map((entries) => entries.map((e) => e.animeId).toSet());
  }

  /// Gets anime IDs that should never be recommended:
  /// Returns anime IDs that should be excluded from Home recommendations:
  /// completed, watching, on_hold, and dropped.
  Future<Set<int>> getExcludedRecommendationIds() async {
    final query = _db.select(_db.collectionEntries)
      ..where((t) => t.collectionId.isIn(const [
            'completed',
            'watching',
            'on_hold',
            'dropped',
          ]));
    final entries = await query.get();
    return entries.map((e) => e.animeId).toSet();
  }

  /// Live reactive stream of anime IDs excluded from Home recommendations.
  Stream<Set<int>> watchExcludedRecommendationIds() {
    final query = _db.select(_db.collectionEntries)
      ..where((t) => t.collectionId.isIn(const [
            'completed',
            'watching',
            'on_hold',
            'dropped',
          ]));
    return query.watch().map((entries) => entries.map((e) => e.animeId).toSet());
  }

  /// Live reactive stream of all available collections ordered by sortOrder.
  Stream<List<Collection>> watchCollections() {
    return (_db.select(_db.collections)
          ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
        .watch();
  }

  /// Live reactive map of built-in (system) collections keyed by ID.
  Stream<Map<String, Collection>> watchSystemCollectionsMap() {
    return (_db.select(_db.collections)
          ..where((t) => t.isSystem.equals(true)))
        .watch()
        .map((rows) => {for (final r in rows) r.id: r});
  }

  /// Renames a built-in (system) collection's display label without altering
  /// its ID or system protection.
  Future<void> renameSystemCollection(
    String id, {
    required String name,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;

    await (_db.update(_db.collections)
          ..where((t) => t.id.equals(id) & t.isSystem.equals(true)))
        .write(
      CollectionsCompanion(
        name: Value(trimmed),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Live reactive stream of user-created (non-system) collections.
  Stream<List<Collection>> watchCustomCollections() {
    return (_db.select(_db.collections)
          ..where((t) => t.isSystem.equals(false))
          ..orderBy([
            (t) => OrderingTerm.asc(t.sortOrder),
            (t) => OrderingTerm.asc(t.createdAt),
          ]))
        .watch();
  }

  /// Creates a new custom (non-system) collection and returns it.
  Future<Collection> createCustomCollection({
    required String name,
    String? description,
    String iconName = 'folder',
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Collection name cannot be empty');
    }

    final existing = await (_db.select(_db.collections)
          ..orderBy([(t) => OrderingTerm.desc(t.sortOrder)])
          ..limit(1))
        .getSingleOrNull();
    final nextSortOrder = (existing?.sortOrder ?? 5) + 1;
    final now = DateTime.now();
    final id = 'custom_${now.microsecondsSinceEpoch}';

    await _db.into(_db.collections).insert(
          CollectionsCompanion.insert(
            id: id,
            name: trimmed,
            description: Value(
              description?.trim().isNotEmpty == true ? description!.trim() : null,
            ),
            isSystem: const Value(false),
            iconName: Value(iconName),
            sortOrder: Value(nextSortOrder),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );

    return (_db.select(_db.collections)..where((t) => t.id.equals(id)))
        .getSingle();
  }

  /// Renames or updates a custom (non-system) collection.
  Future<void> updateCustomCollection(
    String id, {
    required String name,
    String? description,
    String? iconName,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;

    await (_db.update(_db.collections)
          ..where((t) => t.id.equals(id) & t.isSystem.equals(false)))
        .write(
      CollectionsCompanion(
        name: Value(trimmed),
        description: description == null
            ? const Value.absent()
            : Value(description.trim().isNotEmpty ? description.trim() : null),
        iconName: iconName == null ? const Value.absent() : Value(iconName),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Deletes a custom (non-system) collection and all of its entries.
  Future<void> deleteCustomCollection(String id) async {
    await _db.transaction(() async {
      final col = await (_db.select(_db.collections)
            ..where((t) => t.id.equals(id) & t.isSystem.equals(false)))
          .getSingleOrNull();
      if (col == null) return;

      await (_db.delete(_db.collectionEntries)
            ..where((t) => t.collectionId.equals(id)))
          .go();
      await (_db.delete(_db.collections)
            ..where((t) => t.id.equals(id) & t.isSystem.equals(false)))
          .go();
    });
  }

  /// Returns all custom collection IDs containing [animeId].
  Future<Set<String>> getAnimeCustomCollectionIds(int animeId) async {
    final query = (_db.select(_db.collectionEntries)
          ..where((t) => t.animeId.equals(animeId)))
        .join([
      innerJoin(
        _db.collections,
        _db.collections.id.equalsExp(_db.collectionEntries.collectionId),
      ),
    ])
      ..where(_db.collections.isSystem.equals(false));

    final rows = await query.get();
    return rows
        .map((r) => r.readTable(_db.collections).id)
        .toSet();
  }

  /// Toggles [anime] membership in a collection. Returns `true` if added.
  Future<bool> toggleAnimeInCollection(
    String collectionId,
    AnimeMedia anime,
  ) async {
    final existing = await (_db.select(_db.collectionEntries)
          ..where((t) =>
              t.collectionId.equals(collectionId) &
              t.animeId.equals(anime.id)))
        .getSingleOrNull();

    if (existing != null) {
      await (_db.delete(_db.collectionEntries)
            ..where((t) =>
                t.collectionId.equals(collectionId) &
                t.animeId.equals(anime.id)))
          .go();
      return false;
    }

    await _db.transaction(() async {
      await _db.into(_db.animeRecords).insertOnConflictUpdate(
            _animeToCompanion(anime),
          );
      await _db.into(_db.collectionEntries).insertOnConflictUpdate(
            CollectionEntriesCompanion.insert(
              collectionId: collectionId,
              animeId: anime.id,
              addedAt: Value(DateTime.now()),
            ),
          );
    });
    return true;
  }

  /// Live reactive stream of item counts mapped by collectionId:
  /// e.g. `{'favorites': 4, 'watching': 2, ...}`
  Stream<Map<String, int>> watchAllCollectionCounts() {
    final countExp = _db.collectionEntries.animeId.count();
    final query = _db.selectOnly(_db.collectionEntries)
      ..addColumns([_db.collectionEntries.collectionId, countExp])
      ..groupBy([_db.collectionEntries.collectionId]);

    return query.watch().map((rows) {
      final map = <String, int>{};
      for (final row in rows) {
        final colId = row.read(_db.collectionEntries.collectionId);
        final count = row.read(countExp);
        if (colId != null && count != null) {
          map[colId] = count;
        }
      }
      return map;
    });
  }

  /// Live reactive stream of up to 4 cover URLs per custom collection for
  /// rendering folder/playlist card previews.
  Stream<Map<String, List<String>>> watchCustomCollectionCoverPreviews() {
    final query = (_db.select(_db.collectionEntries)
          ..orderBy([(t) => OrderingTerm.desc(t.addedAt)]))
        .join([
      innerJoin(
        _db.collections,
        _db.collections.id.equalsExp(_db.collectionEntries.collectionId),
      ),
      innerJoin(
        _db.animeRecords,
        _db.animeRecords.id.equalsExp(_db.collectionEntries.animeId),
      ),
    ])
      ..where(_db.collections.isSystem.equals(false));

    return query.watch().map((rows) {
      final previews = <String, List<String>>{};
      for (final row in rows) {
        final colId = row.readTable(_db.collections).id;
        final coverUrl = row.readTable(_db.animeRecords).coverUrl;
        if (coverUrl == null || coverUrl.isEmpty) continue;
        final list = previews.putIfAbsent(colId, () => <String>[]);
        if (list.length < 4) {
          list.add(coverUrl);
        }
      }
      return previews;
    });
  }

  /// Helper: converts AnimeMedia to Drift Companion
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

  /// Helper: converts Drift AnimeRecord to AnimeMedia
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

