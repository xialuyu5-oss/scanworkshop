import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

part 'database.g.dart';

/// Folders table (`folders(id, name, created_at)`).
@DataClassName('FolderRow')
class Folders extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  DateTimeColumn get createdAt => dateTime()();
}

/// Documents table (`documents(id, title, folder_id, created_at, updated_at)`).
@DataClassName('DocumentRow')
class Documents extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text()();
  IntColumn get folderId => integer()
      .nullable()
      .references(Folders, #id, onDelete: KeyAction.setNull)();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
}

/// Pages table storing rendered outputs, edit recipe, and recognised text.
@DataClassName('PageRow')
class Pages extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get documentId =>
      integer().references(Documents, #id, onDelete: KeyAction.cascade)();
  IntColumn get position => integer()();
  TextColumn get sourcePath => text()();
  TextColumn get pagePath => text()();
  /// Revision of the rendered image at [pagePath].
  IntColumn get imageVersion => integer().withDefault(const Constant(1))();
  TextColumn get thumbPath => text()();
  IntColumn get width => integer()();
  IntColumn get height => integer()();

  /// JSON array of 8 normalized corner coordinates `[tl.x, tl.y, ..., bl.y]`.
  TextColumn get quad => text()();

  /// Saved crop preset and the original physical layout of a composed sheet.
  TextColumn get cropPaper => text().nullable()();
  TextColumn get sheetOptions => text().nullable()();

  /// Clockwise rotation in degrees (`0`, `90`, `180`, `270`).
  IntColumn get rotation => integer()();
  TextColumn get filter => text()();
  RealColumn get brightness => real()();
  RealColumn get contrast => real()();
  TextColumn get ocrText => text().nullable()();

  /// JSON list of recognised lines with bounding quads and confidence.
  TextColumn get ocrLines => text().nullable()();
  DateTimeColumn get ocrAt => dateTime().nullable()();
  /// Image revision used to produce the stored OCR, if known.
  IntColumn get ocrImageVersion => integer().nullable()();
}

/// Key-value settings table (`settings(key, value)`).
@DataClassName('SettingRow')
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Local SQLite database for ScanWorkshop, stored in application support.
@DriftDatabase(tables: [Folders, Documents, Pages, Settings])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  /// Creates an isolated in-memory database for tests.
  AppDatabase.inMemory() : super(NativeDatabase.memory());

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 1 || from > 2 || to != 3) {
            throw StateError('Unsupported database migration from $from to $to');
          }
          await transaction(() async {
            if (from == 1) {
              await m.addColumn(pages, pages.imageVersion);
              await m.addColumn(pages, pages.ocrImageVersion);
              // A v1 result might have arrived after its image was replaced.
              await customStatement(
                'UPDATE pages SET ocr_text = NULL, ocr_lines = NULL, ocr_at = NULL',
              );
            }
            await m.addColumn(pages, pages.cropPaper);
            await m.addColumn(pages, pages.sheetOptions);
            // A restart after commit must not try to add these columns again.
            await customStatement('PRAGMA user_version = 3');
          });
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );

  static QueryExecutor _openConnection() => driftDatabase(
        name: 'scanworkshop',
        native: const DriftNativeOptions(
          databaseDirectory: getApplicationSupportDirectory,
        ),
      );
}

/// Provides the app's Drift database instance. Override in tests with
/// [AppDatabase.inMemory].
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});
