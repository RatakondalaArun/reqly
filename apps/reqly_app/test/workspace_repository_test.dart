import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reqly_app/data/db/database.dart';
import 'package:reqly_app/data/repositories/repositories.dart';
import 'package:reqly_core/reqly_core.dart';

import 'helpers.dart';

void main() {
  late AppDatabase db;
  late WorkspaceRepository repo;
  late String project;

  setUp(() async {
    db = memoryDb();
    repo = WorkspaceRepository(db);
    project = await repo.ensureDefaultProject();
  });
  tearDown(() => db.close());

  Future<List<String>> names(String? folder) async => [
    for (final r in (await repo.watchTree(project).first).allRequests.where((r) => r.collectionId == folder)) r.name,
  ];

  test('projects: create, rename, counts, last one cannot be deleted', () async {
    final projects = ProjectRepository(db);
    final other = await projects.create('Payments');
    await projects.rename(other, 'Payments gateway');
    await repo.createFolder(other, 'Cards');
    await repo.saveRequest(other, RequestSpec(name: 'Charge'));
    final list = await projects.watchAll().first;
    expect(list.map((p) => p.project.name), ['My workspace', 'Payments gateway']);
    expect((list.last.folders, list.last.requests), (1, 1));

    await projects.delete(other);
    expect(await db.select(db.requests).get(), isEmpty, reason: 'cascade');
    expect(() => projects.delete(project), throwsStateError);
  });

  test('tree stream sees folder changes after requests were loaded', () async {
    final folder = await repo.createFolder(project, 'Users');
    final trees = repo.watchTree(project);
    final names = <String>[];
    final sub = trees.listen((t) => names.add(t.folders.map((f) => f.collection.name).join(',')));
    await pumpEventQueue();
    await repo.renameFolder(folder, 'People');
    await pumpEventQueue();
    await sub.cancel();
    expect(names.last, 'People');
  });

  test('new requests go last; reorder by index; v1 equal keys are spread', () async {
    for (final n in ['a', 'b', 'c']) {
      await repo.saveRequest(project, RequestSpec(name: n));
    }
    expect(await names(null), ['a', 'b', 'c']);
    final c = (await repo.watchTree(project).first).rootRequests.last;
    await repo.moveRequest(c.id, projectId: project, index: 0);
    expect(await names(null), ['c', 'a', 'b']);

    // Rows from schema v1 all have sort key 'm'.
    await db.customStatement("UPDATE requests SET sort_key = 'm'");
    final a = (await repo.watchTree(project).first).rootRequests.firstWhere((r) => r.name == 'a');
    await repo.moveRequest(a.id, projectId: project, index: 2);
    final order = await names(null);
    expect(order.last, 'a');
    expect(order.toSet(), {'a', 'b', 'c'});
  });

  test('saving keeps project and place; folder change moves to the end there', () async {
    final other = await ProjectRepository(db).create('Other');
    final spec = await repo.saveRequest(project, RequestSpec(name: 'x'));
    await repo.saveRequest(project, RequestSpec(name: 'y'));
    await repo.moveRequest(spec.id, projectId: project, index: 1);
    // Saving from a tab while another project is active keeps it here.
    await repo.saveRequest(other, spec.copyWith(url: 'https://x.dev'));
    expect((await repo.requestRow(spec.id))!.projectId, project);
    expect(await names(null), ['y', 'x']);
  });

  test('folders: move with cycle check, across projects with contents', () async {
    final other = await ProjectRepository(db).create('Other');
    final a = await repo.createFolder(project, 'A');
    final b = await repo.createFolder(project, 'B', parentId: a);
    final req = await repo.saveRequest(project, RequestSpec(name: 'r', collectionId: b));

    expect(await repo.canMoveFolder(a, b), isFalse);
    expect(await repo.canMoveFolder(b, null), isTrue);
    expect(() => repo.moveFolder(a, projectId: project, parentId: b), throwsArgumentError);

    await repo.moveFolder(a, projectId: other);
    expect((await repo.folder(b))!.projectId, other);
    expect((await repo.requestRow(req.id))!.projectId, other);
    expect((await repo.watchTree(project).first).folders, isEmpty);
  });

  test('duplicate request and deep folder copy', () async {
    final a = await repo.createFolder(project, 'A');
    final b = await repo.createFolder(project, 'B', parentId: a);
    await repo.createFolder(project, 'Z');
    final r1 = await repo.saveRequest(project, RequestSpec(name: 'one', collectionId: a, tags: ['smoke']));
    await repo.saveRequest(project, RequestSpec(name: 'two', collectionId: b));
    await repo.saveRequest(project, RequestSpec(name: 'three', collectionId: a));

    final copy = await repo.duplicateRequest(r1.id);
    expect(copy.name, 'one copy');
    expect(await names(a), ['one', 'one copy', 'three']);
    expect(await repo.tagsOf(copy.id), ['smoke']);

    final folderCopy = await repo.duplicateFolder(a);
    final tree = await repo.watchTree(project).first;
    expect(tree.folders.map((f) => f.collection.name), ['A', 'A copy', 'Z']);
    final node = tree.folders[1];
    expect(node.collection.id, folderCopy);
    expect(node.requests.map((r) => r.name), ['one', 'one copy', 'three']);
    expect(node.folders.single.requests.single.name, 'two');
    expect(node.requests.first.id, isNot(r1.id));
    expect(WorkspaceRepository.specOf(node.requests.first).collectionId, folderCopy);
  });

  test('delete and undo restores the request with its tags', () async {
    final f = await repo.createFolder(project, 'F');
    final spec = await repo.saveRequest(
      project,
      RequestSpec(name: 'r', collectionId: f, tags: ['Auth', 'auth', 'x y']),
    );
    expect(spec.tags, ['auth', 'x-y']);
    final deleted = await repo.deleteRequest(spec.id);
    expect(await repo.requestRow(spec.id), isNull);
    await repo.restoreRequest(deleted!);
    expect((await repo.requestRow(spec.id))!.collectionId, f);
    expect(await repo.tagsOf(spec.id), ['auth', 'x-y']);

    // Folder gone too: back at the project root.
    final again = await repo.deleteRequest(spec.id);
    await repo.deleteFolder(f);
    await repo.restoreRequest(again!);
    expect((await repo.requestRow(spec.id))!.collectionId, isNull);
  });

  test('tags: set, counts, rules', () async {
    final a = await repo.saveRequest(project, RequestSpec(name: 'a'));
    final b = await repo.saveRequest(project, RequestSpec(name: 'b'));
    await repo.setTags(a.id, ['smoke', 'auth']);
    await repo.setTags(b.id, ['smoke', 'bad tag!', '']);
    expect(await repo.tagsOf(b.id), ['smoke']);
    expect((await repo.loadRequest(a.id))!.tags, ['smoke', 'auth']);
    expect(await repo.watchTagCounts(project).first, [('smoke', 2), ('auth', 1)]);
    expect(TagRules.normalize('  Release Candidate '), 'release-candidate');
    expect(TagRules.normalize('x' * 25), isNull);
  });

  test('migration v1 to v2 creates request_tags and copies tags', () async {
    final file = NativeDatabase.memory(
      setup: (raw) {
        raw.execute('''
          CREATE TABLE projects (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, sort_key TEXT NOT NULL DEFAULT 'm',
            created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
          CREATE TABLE collections (id TEXT NOT NULL PRIMARY KEY, project_id TEXT NOT NULL, parent_id TEXT,
            name TEXT NOT NULL, auth_json TEXT, sort_key TEXT NOT NULL DEFAULT 'm', created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL);
          CREATE TABLE requests (id TEXT NOT NULL PRIMARY KEY, project_id TEXT NOT NULL, collection_id TEXT,
            name TEXT NOT NULL, method TEXT NOT NULL, url TEXT NOT NULL, spec_json TEXT NOT NULL,
            favorite INTEGER NOT NULL DEFAULT 0, sort_key TEXT NOT NULL DEFAULT 'm', created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL);
          CREATE TABLE environments (id TEXT NOT NULL PRIMARY KEY, project_id TEXT, name TEXT NOT NULL,
            sort_key TEXT NOT NULL DEFAULT 'm', created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
          CREATE TABLE variables (id TEXT NOT NULL PRIMARY KEY, scope TEXT NOT NULL, scope_id TEXT, key TEXT NOT NULL,
            value TEXT, enabled INTEGER NOT NULL DEFAULT 1, secret INTEGER NOT NULL DEFAULT 0,
            sort_key TEXT NOT NULL DEFAULT 'm');
          INSERT INTO projects VALUES ('p', 'P', 'm', 0, 0);
          INSERT INTO requests VALUES ('r', 'p', NULL, 'R', 'GET', '', '{"id":"r","tags":["Smoke","auth"]}', 0, 'm', 0, 0);
          PRAGMA user_version = 1;
        ''');
      },
    );
    final old = AppDatabase(file);
    addTearDown(old.close);
    final tags = await old.select(old.requestTags).get();
    expect(tags.map((t) => t.tag).toSet(), {'smoke', 'auth'});
    final version = await old.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), 3);
    expect(await old.select(old.requests).get(), hasLength(1));
  });
}
