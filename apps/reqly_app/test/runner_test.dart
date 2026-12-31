import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reqly_app/data/repositories/environment_repository.dart';
import 'package:reqly_app/features/runner/runner_controller.dart';
import 'package:reqly_app/state/providers.dart';
import 'package:reqly_core/reqly_core.dart';

import 'helpers.dart';

/// `/login` returns a token for the right password; `/me` needs it.
Future<HttpServer> authServer() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final res = req.response..headers.contentType = ContentType.json;
    if (req.uri.path == '/login' && req.method == 'POST') {
      final body = jsonDecode(await utf8.decodeStream(req)) as Map<String, Object?>;
      if (body['password'] == 'right') {
        res.write(
          jsonEncode({
            'data': {'token': 'tok-123'},
          }),
        );
      } else {
        res
          ..statusCode = 401
          ..write('{"error":"bad password"}');
      }
    } else if (req.uri.path == '/me') {
      if (req.headers.value('authorization') == 'Bearer tok-123') {
        res.write('{"name":"Ada"}');
      } else {
        res
          ..statusCode = 401
          ..write('{"error":"no token"}');
      }
    } else {
      res.statusCode = 404;
    }
    await res.close();
  });
  return server;
}

void main() {
  late HttpServer server;
  setUp(() async => server = await authServer());
  tearDown(() => server.close(force: true));

  Future<({RunTarget target, String envId, ProviderContainer c})> setUpWorkspace(String password) async {
    final db = memoryDb();
    addTearDown(db.close);
    final executor = IoRequestExecutor();
    addTearDown(executor.close);
    final c = await testContainer(db, executor);
    addTearDown(c.dispose);
    final project = c.read(projectIdProvider);
    final repo = c.read(workspaceRepositoryProvider);
    final envs = c.read(environmentRepositoryProvider);
    final envId = await envs.createEnvironment(project, 'Dev');
    await envs.saveVariables(VarScope.environment, envId, [
      Variable(key: 'base', value: 'http://127.0.0.1:${server.port}'),
      Variable(key: 'password', value: password, secret: true),
    ]);
    await c.read(activeEnvironmentIdProvider.notifier).set(envId);
    final folder = await repo.createFolder(project, 'Auth');
    await repo.saveRequest(
      project,
      RequestSpec(
        name: 'Login',
        method: HttpMethod.post,
        url: '{{base}}/login',
        collectionId: folder,
        body: const JsonBody('{"password":"{{password}}"}'),
        extractors: [Extractor(expression: r'$.data.token', variable: 'token', secret: true)],
      ),
    );
    await repo.saveRequest(
      project,
      RequestSpec(
        name: 'Me',
        url: '{{base}}/me',
        collectionId: folder,
        auth: const BearerAuth(token: '{{token}}'),
      ),
    );
    return (target: RunTarget.folder(folder), envId: envId, c: c);
  }

  test('runs Login, extracts the token into the environment, then calls /me', () async {
    final w = await setUpWorkspace('right');
    final c = w.c;
    final runner = c.read(runnerProvider(w.target).notifier);
    await runner.run();
    final state = c.read(runnerProvider(w.target));
    expect(state.phase, RunPhase.finished);
    expect(state.rows.map((r) => r.name), ['Login', 'Me']);
    expect(state.rows.map((r) => r.response?.statusCode), [200, 200]);
    expect(state.passed, 2);
    expect(state.rows.first.set, ['token']);

    // The token was written to the environment as a secret.
    final vars = await c.read(environmentRepositoryProvider).variables(VarScope.environment, w.envId);
    final token = vars.firstWhere((Variable v) => v.key == 'token');
    expect(token.secret, isTrue);
    expect(token.value, 'tok-123');

    // Results JSON leaves secret values out.
    expect(state.toJson(), isNot(contains('tok-123')));
    expect(state.toJson(), isNot(contains('right')));
  });

  test('a wrong password fails /me with 401 and stops the run', () async {
    final w = await setUpWorkspace('wrong');
    final c = w.c;
    final runner = c.read(runnerProvider(w.target).notifier);
    runner.configure((cfg) => cfg.copyWith(stopOnFailure: true, iterations: 3));
    await runner.run();
    final state = c.read(runnerProvider(w.target));
    expect(state.phase, RunPhase.stopped);
    // Login itself returns 401, so the run stops there.
    expect(state.rows, hasLength(1));
    expect(state.rows.single.response?.statusCode, 401);
    expect(state.failed, 1);
  });

  test('without stop on failure, /me runs and fails with 401', () async {
    final w = await setUpWorkspace('wrong');
    final c = w.c;
    final runner = c.read(runnerProvider(w.target).notifier);
    await runner.run();
    final state = c.read(runnerProvider(w.target));
    expect(state.phase, RunPhase.finished);
    expect(state.rows.map((r) => r.response?.statusCode), [401, 401]);
    expect(state.rows.first.set, isEmpty);
  });

  test('4xx can count as passing, order and skipped apply, nothing goes to history', () async {
    final w = await setUpWorkspace('wrong');
    final c = w.c;
    final runner = c.read(runnerProvider(w.target).notifier);
    final tree = await c.read(workspaceRepositoryProvider).watchTree(c.read(projectIdProvider)).first;
    final ids = w.target.requestsIn(tree).map((r) => r.id).toList();
    runner.configure((cfg) => cfg.copyWith(errorsPass: true, order: ids.reversed.toList(), iterations: 2));
    await runner.run();
    var state = c.read(runnerProvider(w.target));
    expect(state.rows.map((r) => '${r.iteration}:${r.name}'), ['1:Me', '1:Login', '2:Me', '2:Login']);
    expect(state.passed, 4);
    expect(await c.read(historyRepositoryProvider).watchRecent().first, isEmpty);

    runner.configure((cfg) => cfg.copyWith(skipped: {ids.first}, iterations: 1));
    await runner.run();
    state = c.read(runnerProvider(w.target));
    expect(state.rows.map((r) => r.name), ['Me']);
  });
}
