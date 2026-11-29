import 'package:drift/drift.dart';

/// Caches fetched episode lists per `(animeId, providerId)` for offline
/// browsing and instant stale-while-revalidate loading.
class CachedProviderEpisodes extends Table {
  IntColumn get animeId => integer()();
  TextColumn get providerId => text()();
  TextColumn get providerTitle => text().withDefault(const Constant(''))();
  RealColumn get matchScore => real().withDefault(const Constant(1.0))();
  TextColumn get episodesJson => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {animeId, providerId};
}

