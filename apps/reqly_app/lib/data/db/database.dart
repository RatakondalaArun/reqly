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

/// Tags of saved requests, copied from `RequestSpec.tags` on every save so
/// the sidebar can filter with a query. Added in schema v2.
class RequestTags extends Table {
  TextColumn get requestId => text().references(Requests, #id, onDelete: KeyAction.cascade)();
  TextColumn get tag => text()();

  @override
  Set<Column<Object>> get primaryKey => {requestId, tag};
}

class Environments extends Table {
  TextColumn get id => text()();
  TextColumn get projectId => text().nullable().references(Projects, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();

  /// Swatch name (`green`, `amber`, …) for the switcher dot. Added in v3.
  TextColumn get color => text().nullable()();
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

  /// Environment id, collection id, or (for `global`) the project id.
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
  tables: [
    Projects,
    Collections,
    Requests,
    RequestTags,
    Environments,
    Variables,
    HistoryEntries,
    AppSettings,
    OpenTabs,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await customStatement('CREATE INDEX idx_requests_collection ON requests (collection_id)');
      await customStatement('CREATE INDEX idx_history_created ON history_entries (created_at DESC)');
      await customStatement('CREATE INDEX idx_request_tags_tag ON request_tags (tag)');
      await customStatement('CREATE INDEX idx_variables_scope ON variables (scope, scope_id)');
    },
    // Each schema version adds a step here and a case in
    // test/database_test.dart.
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(requestTags);
        await customStatement('CREATE INDEX idx_request_tags_tag ON request_tags (tag)');
        await _backfillTags();
      }
      if (from < 3) {
        await m.addColumn(environments, environments.color);
        await customStatement('CREATE INDEX IF NOT EXISTS idx_variables_scope ON variables (scope, scope_id)');
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// v1 kept tags only inside `spec_json`; copy them into `request_tags`.
  Future<void> _backfillTags() async {
    final rows = await customSelect(
      "SELECT r.id AS id, j.value AS tag FROM requests r, json_each(r.spec_json, '\$.tags') j "
      "WHERE json_valid(r.spec_json) AND j.type = 'text'",
    ).get();
    for (final r in rows) {
      await customStatement('INSERT OR IGNORE INTO request_tags (request_id, tag) VALUES (?, ?)', [
        r.read<String>('id'),
        r.read<String>('tag').toLowerCase(),
      ]);
    }
  }
}
