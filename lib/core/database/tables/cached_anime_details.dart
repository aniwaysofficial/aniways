import 'package:drift/drift.dart';

/// Caches the raw AniList details JSON for an anime so the details screen
/// can render full metadata immediately and work offline.
class CachedAnimeDetails extends Table {
  IntColumn get animeId => integer()();
  TextColumn get detailsJson => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {animeId};
}

