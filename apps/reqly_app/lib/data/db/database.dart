import 'package:drift/drift.dart';

part 'database.g.dart';

/// A workspace that owns collections, requests and environments.
class Projects extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get sortKey => text().withDefault(const Constant('m'))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// A folder. [parentId] is null for top-level folders.
class Collections extends Table {
  TextColumn get id => text()();
  TextColumn get projectId => text().references(Projects, #id, onDelete: KeyAction.cascade)();
  TextColumn get parentId => text().nullable().references(Collections, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();

  /// `AuthConfig` JSON inherited by requests inside; null means inherit further.
  TextColumn get authJson => text().nullable()();
  TextColumn get sortKey => text().withDefault(const Constant('m'))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// A saved request. The full config is in [specJson]; the other columns are
/// copies for listing and search.
class Requests extends Table {
  TextColumn get id => text()();
  TextColumn get projectId => text().references(Projects, #id, onDelete: KeyAction.cascade)();
  TextColumn get collectionId => text().nullable().references(Collections, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();
  TextColumn get method => text()();
  TextColumn get url => text()();
  TextColumn get specJson => text()();
  BoolColumn get favorite => boolean().withDefault(const Constant(false))();
  TextColumn get sortKey => text().withDefault(const Constant('m'))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class Environments extends Table {
  TextColumn get id => text()();
  TextColumn get projectId => text().nullable().references(Projects, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();
  TextColumn get sortKey => text().withDefault(const Constant('m'))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Variables of every scope except request-local ones (those live in the
/// request spec). For secret variables [value] is null and the value is in
/// the OS keychain under `reqly/var/<id>`.
@DataClassName('VariableRow')
class Variables extends Table {
  TextColumn get id => text()();

  /// `global`, `environment` or `collection`.
  TextColumn get scope => text()();

  /// Environment or collection id; null for global.
  TextColumn get scopeId => text().nullable()();
  TextColumn get key => text()();
  TextColumn get value => text().nullable()();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();
  BoolColumn get secret => boolean().withDefault(const Constant(false))();
  TextColumn get sortKey => text().withDefault(const Constant('m'))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// One send. Stores the request as written (with `{{variables}}`, so
/// environment secrets are never copied here) and the response summary.
class HistoryEntries extends Table {
  TextColumn get id => text()();
  TextColumn get requestId => text().nullable()();
  TextColumn get method => text()();
  TextColumn get url => text()();
  TextColumn get specJson => text()();
  IntColumn get status => integer().nullable()();
  TextColumn get errorKind => text().nullable()();
  IntColumn get durationMs => integer()();
  IntColumn get sizeBytes => integer().nullable()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Tabs open at quit, restored at launch.
@DataClassName('OpenTabRow')
class OpenTabs extends Table {
  TextColumn get id => text()();
  IntColumn get position => integer()();
  TextColumn get specJson => text()();
  TextColumn get savedRequestId => text().nullable()();
  BoolColumn get active => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DriftDatabase(
  tables: [Projects, Collections, Requests, Environments, Variables, HistoryEntries, AppSettings, OpenTabs],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await customStatement('CREATE INDEX idx_requests_collection ON requests (collection_id)');
      await customStatement('CREATE INDEX idx_history_created ON history_entries (created_at DESC)');
    },
    // Each future schema version adds a step here and a case in
    // test/database_test.dart.
    onUpgrade: (m, from, to) async {},
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
