import 'package:drift/drift.dart';
import 'anime_records.dart';

/// Tracks downloaded and queued episodes for offline playback.
class DownloadedEpisodes extends Table {
  IntColumn get animeId => integer().references(AnimeRecords, #id)();
  IntColumn get episodeNumber => integer()();

  /// `'sub'` or `'dub'`.
  TextColumn get audio => text().withDefault(const Constant('sub'))();

  TextColumn get episodeTitle => text().nullable()();
  TextColumn get episodeThumbnail => text().nullable()();
  TextColumn get providerId => text().nullable()();
  TextColumn get quality => text().nullable()();

  /// Directory containing `index.m3u8`/video, segments, and `.vtt` subtitles.
  TextColumn get localDir => text()();

  /// Path to the playable local `.m3u8` or `.mp4` file.
  TextColumn get localVideoPath => text()();

  /// JSON list of `{localPath, label, srclang, isDefault}`.
  TextColumn get subtitlesJson => text().withDefault(const Constant('[]'))();

  IntColumn get introStart => integer().nullable()();
  IntColumn get introEnd => integer().nullable()();
  IntColumn get outroStart => integer().nullable()();
  IntColumn get outroEnd => integer().nullable()();

  IntColumn get totalBytes => integer().withDefault(const Constant(0))();
  IntColumn get downloadedBytes => integer().withDefault(const Constant(0))();

  /// `'queued'`, `'downloading'`, `'paused'`, `'completed'`, `'failed'`.
  TextColumn get status => text().withDefault(const Constant('queued'))();
  TextColumn get errorMessage => text().nullable()();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {animeId, episodeNumber, audio};
}

