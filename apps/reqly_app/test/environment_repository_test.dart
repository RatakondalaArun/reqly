import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reqly_app/data/db/database.dart';
import 'package:reqly_app/data/repositories/environment_repository.dart';
import 'package:reqly_app/data/repositories/repositories.dart';
import 'package:reqly_app/data/secrets/secret_store.dart';
import 'package:reqly_core/reqly_core.dart';

import 'helpers.dart';

void main() {
  late AppDatabase db;
  late MemoryBackend backend;
  late SecretStore secrets;
  late EnvironmentRepository envs;
  late WorkspaceRepository repo;
  late String project;

  setUp(() async {
    db = memoryDb();
    backend = MemoryBackend();
    secrets = SecretStore(backend);
    await secrets.load();
    envs = EnvironmentRepository(db, secrets);
    repo = WorkspaceRepository(db, secrets);
    project = await repo.ensureDefaultProject();
  });
  tearDown(() => db.close());

  /// Every text value in every table, to prove secrets are not stored.
  Future<String> dump() async {
    final out = StringBuffer();
    for (final table in ['requests', 'variables', 'open_tabs', 'collections', 'environments', 'history_entries']) {
      for (final row in await db.customSelect('SELECT * FROM $table').get()) {
        out.writeln(row.data.values.join('|'));
      }
    }
    return out.toString();
  }

  test('environments: create with colours, rename, counts, duplicate with secrets', () async {
    final dev = await envs.createEnvironment(project, 'Development');
    final stg = await envs.createEnvironment(project, 'Staging');
    await envs.renameEnvironment(stg, 'Staging EU');
    await envs.saveVariables(VarScope.environment, dev, [
      Variable(key: 'base', value: 'http://localhost'),
      Variable(key: 'token', value: 'tok-very-secret', secret: true),
    ]);
    final list = await envs.watchEnvironments(project).first;
    expect(list.map((e) => (e.environment.name, e.variables, e.environment.color)), [
      ('Development', 2, 'green'),
      ('Staging EU', 0, 'amber'),
    ]);

    final copy = await envs.duplicateEnvironment(dev);
    final copied = await envs.variables(VarScope.environment, copy);
    expect(copied.map((v) => (v.key, v.value, v.secret)), [
      ('base', 'http://localhost', false),
      ('token', 'tok-very-secret', true),
    ]);
    expect(copied.last.id, isNot((await envs.variables(VarScope.environment, dev)).last.id));
  });

  test('secret values never reach the database; deleting removes them from the keychain', () async {
    final dev = await envs.createEnvironment(project, 'Development');
    final token = Variable(key: 'token', value: 'tok-very-secret', secret: true);
    await envs.saveVariables(VarScope.environment, dev, [token]);
    expect(await dump(), isNot(contains('tok-very-secret')));
    expect(backend.values[SecretStore.variableKey(token.id)], 'tok-very-secret');

    // Saving again without a value keeps the stored secret.
    await envs.saveVariables(VarScope.environment, dev, [token.copyWith(key: 'access_token')]);
    expect((await envs.variables(VarScope.environment, dev)).single.value, 'tok-very-secret');

    // Turning it into text moves the value to the database and out of the keychain.
    await envs.saveVariables(VarScope.environment, dev, [
      Variable(id: token.id, key: 'access_token', value: 'now-plain'),
    ]);
    expect(backend.values, isEmpty);

    await envs.saveVariables(VarScope.environment, dev, [Variable(key: 's', value: 'another-secret', secret: true)]);
    await envs.deleteEnvironment(dev);
    expect(backend.values, isEmpty);
    expect(await db.select(db.variables).get(), isEmpty);
  });

  test('folder variables and auth; deleting a folder cleans its variables', () async {
    final users = await repo.createFolder(project, 'Users');
    await envs.saveVariables(VarScope.collection, users, [Variable(key: 'k', value: 'secret-1', secret: true)]);
    await envs.setFolderAuth(users, const BearerAuth(token: '{{token}}'));
    expect(await envs.folderAuth(users), const BearerAuth(token: '{{token}}'));
    final byFolder = await envs.watchFolderVariables(project).first;
    expect(byFolder[users]!.single.value, 'secret-1');

    await repo.deleteFolder(users);
    expect(await db.select(db.variables).get(), isEmpty);
    expect(backend.values, isEmpty);
  });

  test('request-local secrets go to the keychain, survive rename, copy and undo', () async {
    final spec = RequestSpec(
      name: 'r',
      variables: [
        Variable(key: 'pw', value: 'hunter2-secret', secret: true),
        Variable(key: 'a', value: 'plain'),
      ],
    );
    await repo.saveRequest(project, spec);
    expect(await dump(), isNot(contains('hunter2-secret')));
    expect((await repo.loadRequest(spec.id))!.variables.first.value, 'hunter2-secret');

    await repo.renameRequest(spec.id, 'renamed');
    expect((await repo.loadRequest(spec.id))!.variables.first.value, 'hunter2-secret');

    final copy = await repo.duplicateRequest(spec.id);
    expect(copy.variables.first.value, 'hunter2-secret');

    final deleted = await repo.deleteRequest(spec.id);
    expect(backend.values.containsKey(SecretStore.requestKey(spec.id)), isFalse);
    await repo.restoreRequest(deleted!);
    expect((await repo.loadRequest(spec.id))!.variables.first.value, 'hunter2-secret');
  });

  test('open tabs keep secrets in the keychain and prune closed tabs', () async {
    final tabs = TabsRepository(db, secrets);
    final spec = RequestSpec(
      variables: [Variable(key: 'pw', value: 'tab-secret-value', secret: true)],
    );
    await tabs.save([StoredTab('t1', spec, null, active: true)]);
    expect(await dump(), isNot(contains('tab-secret-value')));
    expect((await tabs.load()).single.spec.variables.single.value, 'tab-secret-value');
    await tabs.save(const []);
    expect(backend.values, isEmpty);
  });

  test('keychain unavailable: store says so and secret writes fail', () async {
    final failing = MemoryBackend()..fail = true;
    final store = SecretStore(failing);
    await store.load();
    expect(store.available, isFalse);
    expect(store.ready, isFalse);
    final e = EnvironmentRepository(db, store);
    final dev = await e.createEnvironment(project, 'Dev');
    expect(
      () => e.saveVariables(VarScope.environment, dev, [Variable(key: 't', value: 'x', secret: true)]),
      throwsA(isA<SecretStoreUnavailable>()),
    );
    expect(await db.select(db.variables).get(), isEmpty);
  });

  test('migration v2 to v3 adds environments.color', () async {
    final old = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) => raw.execute('''
          CREATE TABLE projects (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, sort_key TEXT NOT NULL DEFAULT 'm',
            created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
          CREATE TABLE environments (id TEXT NOT NULL PRIMARY KEY, project_id TEXT, name TEXT NOT NULL,
            sort_key TEXT NOT NULL DEFAULT 'm', created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
          CREATE TABLE variables (id TEXT NOT NULL PRIMARY KEY, scope TEXT NOT NULL, scope_id TEXT, key TEXT NOT NULL,
            value TEXT, enabled INTEGER NOT NULL DEFAULT 1, secret INTEGER NOT NULL DEFAULT 0,
            sort_key TEXT NOT NULL DEFAULT 'm');
          INSERT INTO projects VALUES ('p', 'P', 'm', 0, 0);
          INSERT INTO environments VALUES ('e', 'p', 'Dev', 'm', 0, 0);
          PRAGMA user_version = 2;
        '''),
      ),
    );
    addTearDown(old.close);
    final rows = await old.select(old.environments).get();
    expect(rows.single.name, 'Dev');
    expect(rows.single.color, isNull);
    final v = await old.customSelect('PRAGMA user_version').getSingle();
    expect(v.read<int>('user_version'), 3);
  });
}
