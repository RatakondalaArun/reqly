import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reqly_app/data/body_files.dart';
import 'package:reqly_app/data/repositories/environment_repository.dart';
import 'package:reqly_app/data/repositories/repositories.dart';
import 'package:reqly_app/data/secrets/secret_store.dart';
import 'package:reqly_app/features/response/response_view.dart';
import 'package:reqly_app/features/runner/runner_controller.dart';
import 'package:reqly_app/features/shell/shortcut_map.dart';
import 'package:reqly_app/platform/hotkey.dart';
import 'package:reqly_app/state/providers.dart';
import 'package:reqly_app/state/tabs_controller.dart';
import 'package:reqly_core/reqly_core.dart';

import 'helpers.dart';

ResponseData response(BodyRef body, {int status = 200}) => ResponseData(
  statusCode: status,
  reason: 'OK',
  headers: const [('content-type', 'application/json')],
  cookies: const [],
  body: body,
  wireBytes: body.length,
  timing: const Timing(timeToFirstByte: Duration(milliseconds: 1), total: Duration(milliseconds: 2)),
  redirects: const [],
  finalUri: Uri.parse('http://x.dev/'),
  method: HttpMethod.get,
);

ExecutionOutcome ok(BodyRef body, {int status = 200}) => ExecutionSuccess(
  response(body, status: status),
  startedAt: DateTime.now(),
  elapsed: const Duration(milliseconds: 2),
);

void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('reqly_p7'));
  tearDown(() => tmp.delete(recursive: true));

  File spill(String name, [int size = 10]) =>
      File('${tmp.path}/reqly-body-$name.bin')..writeAsBytesSync(Uint8List(size));

  test('compare keeps at most 32 MB of in-memory bodies, always the newest', () {
    ResponseSnapshot snap(int seq, BodyRef body) =>
        ResponseSnapshot(seq, DateTime.now(), response(body), Duration.zero);
    final mb12 = InMemoryBody(Uint8List(12 * 1024 * 1024));
    final kept = RequestTab.capResponses([
      snap(1, mb12),
      snap(2, mb12),
      snap(3, const FileBody('/tmp/x', 400 * 1024 * 1024)), // on disk: does not count
      snap(4, mb12),
    ]);
    expect(kept.map((s) => s.seq), [2, 3, 4]);
    final huge = InMemoryBody(Uint8List(40 * 1024 * 1024));
    expect(RequestTab.capResponses([snap(1, mb12), snap(2, huge)]).map((s) => s.seq), [2]);
  });

  test('body files are deleted when nobody holds them, on exit and when stale', () {
    final files = BodyFiles(tmp);
    final a = spill('a');
    final b = spill('b');
    files
      ..hold('tab:1', [response(FileBody(a.path, 10))])
      ..hold('tab:2', [response(FileBody(a.path, 10)), response(FileBody(b.path, 10))]);
    files.release('tab:2');
    expect(b.existsSync(), isFalse);
    expect(a.existsSync(), isTrue, reason: 'tab 1 still holds it');
    files.hold('tab:1', const []);
    expect(a.existsSync(), isFalse);

    final c = spill('c');
    files
      ..hold('runner', [response(FileBody(c.path, 10))])
      ..deleteAll();
    expect(c.existsSync(), isFalse);
  });

  test('stale body files from earlier sessions are removed at launch', () async {
    final old = spill('old')..setLastModifiedSync(DateTime.now().subtract(const Duration(days: 2)));
    final fresh = spill('fresh');
    final other = File('${tmp.path}/notes.txt')
      ..writeAsStringSync('keep')
      ..setLastModifiedSync(DateTime.now().subtract(const Duration(days: 2)));
    expect(await BodyFiles(tmp).cleanOld(), 1);
    expect(old.existsSync(), isFalse);
    expect(fresh.existsSync(), isTrue);
    expect(other.existsSync(), isTrue);
  });

  test('closing a tab deletes its spilled response file', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final file = spill('tab', 100);
    final executor = FakeExecutor()..respond = (_) => ok(FileBody(file.path, 100));
    final c = await testContainer(db, executor, overrides: [bodyFilesProvider.overrideWithValue(BodyFiles(tmp))]);
    addTearDown(c.dispose);
    final tabs = c.read(tabsProvider.notifier);
    final id = c.read(tabsProvider).active!.id;
    tabs.updateSpec(id, (s) => s.copyWith(url: 'http://x.dev/'));
    await tabs.send(id);
    expect(file.existsSync(), isTrue);
    tabs.close(id);
    expect(file.existsSync(), isFalse);
  });

  test('the runner keeps bodies for the last 200 rows and for failed rows', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final executor = FakeExecutor()
      ..respond = (r) => ok(
        InMemoryBody(Uint8List.fromList(utf8.encode('{"p":"${r.uri.path}"}'))),
        status: r.uri.path == '/bad' ? 500 : 200,
      );
    final c = await testContainer(db, executor);
    addTearDown(c.dispose);
    final repo = c.read(workspaceRepositoryProvider);
    final project = c.read(projectIdProvider);
    final folder = await repo.createFolder(project, 'F');
    for (final path in ['/a', '/b', '/bad']) {
      await repo.saveRequest(project, RequestSpec(name: path, url: 'http://x.dev$path', collectionId: folder));
    }
    final target = RunTarget.folder(folder);
    final runner = c.read(runnerProvider(target).notifier)..configure((cfg) => cfg.copyWith(iterations: 70));
    await runner.run();
    final rows = c.read(runnerProvider(target)).rows;
    expect(rows, hasLength(210));
    final old = rows.take(10);
    expect(old.where((r) => r.passed).every((r) => !r.bodyKept), isTrue);
    expect(old.where((r) => !r.passed).every((r) => r.bodyKept), isTrue);
    expect(rows.skip(10).every((r) => r.bodyKept), isTrue);
    // Size and status stay when the body goes.
    expect(old.first.response!.bodyBytes, greaterThan(0));
    expect(old.first.response!.statusCode, 200);
  });

  test('large bodies are pretty-printed and indexed in a background isolate', () async {
    final big = jsonEncode([
      for (var i = 0; i < 20000; i++) {'id': i, 'name': 'Item $i'},
    ]);
    final bytes = Uint8List.fromList(utf8.encode(big));
    expect(bytes.length, greaterThan(prepareInIsolateAbove));
    final body = await prepareBody(bytes, contentType: 'application/json', encoding: utf8, truncated: false);
    expect(body.pretty, startsWith('[\n  {\n    "id": 0,'));
    expect(body.prettyDoc!.lineCount, body.pretty!.split('\n').length);
    expect(body.prettyDoc!.foldEnd(0), body.prettyDoc!.lineCount - 1);

    final small = await prepareBody(
      Uint8List.fromList(utf8.encode('{"a":1}')),
      contentType: 'application/json',
      encoding: utf8,
      truncated: false,
    );
    expect(small.pretty, '{\n  "a": 1\n}');
    expect(small.prettyDoc, isNull, reason: 'small bodies are split by the view');

    final cut = await prepareBody(bytes, contentType: 'application/json', encoding: utf8, truncated: true);
    expect(cut.pretty, isNull);
  });

  test('secret values missing from the keychain are counted at launch', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final project = await WorkspaceRepository(db).ensureDefaultProject();
    final secrets = SecretStore.memory();
    final envs = EnvironmentRepository(db, secrets);
    final dev = await envs.createEnvironment(project, 'Dev');
    await envs.saveVariables(VarScope.environment, dev, [
      Variable(key: 'base', value: 'http://localhost'),
      Variable(key: 'token', value: 'tok', secret: true),
      Variable(key: 'empty', value: '', secret: true),
    ]);
    expect(await countLostSecrets(db, secrets), 0, reason: 'empty secrets are stored too');

    // A new keychain: the database still lists the secrets, the store has none.
    final fresh = SecretStore.memory();
    expect(await countLostSecrets(db, fresh), 2);

    // A keychain that could not be read is the other banner's job.
    final broken = SecretStore(MemoryBackend()..fail = true);
    await broken.load();
    expect(await countLostSecrets(db, broken), 0);
  });

  test('shortcut labels follow the platform', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(keys('⇧⌘F'), 'Shift+Ctrl+F');
    expect(keys('⌘↵'), 'Ctrl+Enter');
    expect(keys('⌥⌘C'), 'Alt+Ctrl+C');
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    expect(keys('⌘↵'), '⌘↵');
  });

  test('a Wayland session is recognised (Linux only)', () {
    expect(waylandSession(const {'XDG_SESSION_TYPE': 'wayland'}), Platform.isLinux);
    expect(waylandSession(const {'WAYLAND_DISPLAY': 'wayland-0'}), Platform.isLinux);
    expect(waylandSession(const {'XDG_SESSION_TYPE': 'x11'}), isFalse);
  });
}
