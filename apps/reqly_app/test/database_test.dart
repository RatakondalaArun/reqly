import 'package:flutter_test/flutter_test.dart';
import 'package:reqly_app/data/repositories/repositories.dart';
import 'package:reqly_core/reqly_core.dart';

import 'helpers.dart';

void main() {
  test('schema creates every table and index', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final tables = await db.customSelect("SELECT name FROM sqlite_master WHERE type IN ('table','index')").get();
    final names = tables.map((r) => r.read<String>('name')).toSet();
    expect(
      names,
      containsAll([
        'projects',
        'collections',
        'requests',
        'environments',
        'variables',
        'history_entries',
        'app_settings',
        'open_tabs',
        'request_tags',
        'idx_request_tags_tag',
        'idx_requests_collection',
        'idx_history_created',
      ]),
    );
    final fk = await db.customSelect('PRAGMA foreign_keys').getSingle();
    expect(fk.read<int>('foreign_keys'), 1);
  });

  test('default project is created once', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final repo = WorkspaceRepository(db);
    final a = await repo.ensureDefaultProject();
    final b = await repo.ensureDefaultProject();
    expect(a, b);
  });

  test('save, load, tree and folder cascade', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final repo = WorkspaceRepository(db);
    final project = await repo.ensureDefaultProject();
    final users = await repo.createFolder(project, 'Users');
    final admin = await repo.createFolder(project, 'Admin', parentId: users);
    final spec = RequestSpec(name: 'List users', url: 'https://x.dev/users', collectionId: admin);
    await repo.saveRequest(project, spec);
    await repo.saveRequest(project, RequestSpec(name: 'Health', url: 'https://x.dev/health'));

    final tree = await repo.watchTree(project).first;
    expect(tree.folders.single.collection.name, 'Users');
    expect(tree.folders.single.folders.single.requests.single.name, 'List users');
    expect(tree.rootRequests.single.name, 'Health');
    expect(tree.flatFolders.map((f) => (f.$1.name, f.$2)), [('Users', 0), ('Admin', 1)]);
    expect((await repo.loadRequest(spec.id))!.sameContentAs(spec), isTrue);

    await repo.deleteFolder(users);
    final after = await repo.watchTree(project).first;
    expect(after.folders, isEmpty);
    expect(after.allRequests.map((r) => r.name), ['Health']);
  });

  test('inherited auth walks up folders', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final repo = WorkspaceRepository(db);
    final project = await repo.ensureDefaultProject();
    final top = await repo.createFolder(project, 'Top');
    final child = await repo.createFolder(project, 'Child', parentId: top);
    await db.customStatement(
      "UPDATE collections SET auth_json = '{\"type\":\"bearer\",\"token\":\"t\",\"prefix\":\"Bearer\"}' WHERE id = ?",
      [top],
    );
    expect(await repo.inheritedAuth(child), const BearerAuth(token: 't'));
    expect(await repo.inheritedAuth(null), isNull);
  });

  test('history keeps the newest entries only', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final history = HistoryRepository(db, limit: 3);
    final outcome = ExecutionFailure(
      const ExecutionError(ExecutionErrorKind.timeout, 'x'),
      startedAt: DateTime.now(),
      elapsed: const Duration(milliseconds: 1),
    );
    for (var i = 0; i < 5; i++) {
      await history.add(RequestSpec(url: 'https://x.dev/$i'), outcome);
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    final rows = await history.watchRecent().first;
    expect(rows.map((r) => r.url), ['https://x.dev/4', 'https://x.dev/3', 'https://x.dev/2']);
    expect(rows.first.errorKind, 'timeout');
  });

  test('history does not store secret request variables', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final history = HistoryRepository(db);
    final spec = RequestSpec(
      url: 'https://x.dev',
      variables: [Variable(key: 'pw', value: 'hunter2', secret: true)],
    );
    final outcome = ExecutionFailure(
      const ExecutionError(ExecutionErrorKind.timeout, 'x'),
      startedAt: DateTime.now(),
      elapsed: Duration.zero,
    );
    await history.add(spec, outcome);
    final row = (await history.watchRecent().first).single;
    expect(row.specJson, isNot(contains('hunter2')));
  });

  test('tabs round-trip', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final repo = TabsRepository(db);
    final a = RequestSpec(url: 'https://a.dev');
    final b = RequestSpec(url: 'https://b.dev');
    await repo.save([StoredTab('1', a, null), StoredTab('2', b, b.id, active: true)]);
    final loaded = await repo.load();
    expect(loaded.map((t) => t.spec.url), ['https://a.dev', 'https://b.dev']);
    expect(loaded.last.active, isTrue);
    expect(loaded.last.savedRequestId, b.id);
  });

  test('settings', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final repo = SettingsRepository(db);
    expect(await repo.get('theme_mode'), isNull);
    await repo.set('theme_mode', 'dark');
    await repo.set('theme_mode', 'light');
    expect(await repo.get('theme_mode'), 'light');
  });
}
