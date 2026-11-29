import 'package:drift/drift.dart';
import 'anime_records.dart';

/// Tracks actual active playback duration (excluding pauses, buffering, and
/// skipped segments) aggregated per local calendar day and anime.
class DailyWatchStats extends Table {
  /// Local calendar date key formatted as `YYYY-MM-DD`.
  TextColumn get dateKey => text()();

  IntColumn get animeId => integer().references(AnimeRecords, #id)();

  /// Total active playback time in milliseconds for this anime on [dateKey].
  IntColumn get watchedMs => integer().withDefault(const Constant(0))();

  /// Active playback time in milliseconds while watching Sub.
  IntColumn get subWatchedMs => integer().withDefault(const Constant(0))();

  /// Active playback time in milliseconds while watching Dub.
  IntColumn get dubWatchedMs => integer().withDefault(const Constant(0))();

  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {dateKey, animeId};
}

