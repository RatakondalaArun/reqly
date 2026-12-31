// README screenshots: the real app, rendered headless with seeded data.
//
//   make screenshots        (cd apps/reqly_app && flutter test screenshots)
//
// Writes docs/screenshots/*.png at 2x. Not part of `make check`.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_app/app.dart';
import 'package:reqly_app/data/repositories/environment_repository.dart';
import 'package:reqly_app/features/codegen/codegen_dialog.dart';
import 'package:reqly_app/features/compare/compare_dialog.dart';
import 'package:reqly_app/features/runner/runner_controller.dart';
import 'package:reqly_app/state/providers.dart';
import 'package:reqly_app/state/tabs_controller.dart';
import 'package:reqly_core/reqly_core.dart';

import '../test/helpers.dart';

const _out = '../../docs/screenshots';
const _size = Size(1440, 900);
const _key = ValueKey('screen');

/// Rendered as on macOS, so shortcut labels show ⌘.
final _mac = TargetPlatformVariant.only(TargetPlatform.macOS);

Future<void> _loadFonts() async {
  Future<void> family(String name, List<String> assets) async {
    final loader = FontLoader(name);
    for (final a in assets) {
      loader.addFont(rootBundle.load(a));
    }
    await loader.load();
  }

  const ui = 'packages/reqly_ui/fonts';
  await family('packages/reqly_ui/Inter', ['$ui/Inter-Regular.ttf', '$ui/Inter-Medium.ttf', '$ui/Inter-SemiBold.ttf']);
  await family('packages/reqly_ui/JetBrainsMono', [
    '$ui/JetBrainsMono-Regular.ttf',
    '$ui/JetBrainsMono-Medium.ttf',
    '$ui/JetBrainsMono-SemiBold.ttf',
  ]);
  // The test runner lives under <flutter>/bin/cache/; the icon font is there too.
  final exe = Platform.resolvedExecutable;
  final cache = exe.substring(0, exe.indexOf('/bin/cache/') + '/bin/cache'.length);
  final icons = File('$cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  final loader = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
  await loader.load();
}

/// Example API answers, so every screen shows realistic data.
ExecutionOutcome _answer(ResolvedRequest r) {
  final path = r.uri.path;
  final Object body = switch (path) {
    '/v1/auth/login' => {'token': 'eyJhbGciOiJIUzI1NiJ9.demo', 'expires_in': 3600},
    '/v1/me' => {'id': 'u_1024', 'name': 'Ada Lovelace', 'role': 'admin'},
    '/v1/users' when r.method == HttpMethod.post => {'id': 'u_2048', 'name': 'Grace Hopper', 'created': true},
    _ => {
      'data': [
        for (final (i, n) in ['Ada Lovelace', 'Grace Hopper', 'Alan Turing', 'Katherine Johnson'].indexed)
          {
            'id': 'u_${1024 + i}',
            'name': n,
            'active': i != 2,
            'roles': i == 0 ? ['admin', 'editor'] : ['viewer'],
          },
      ],
      'page': 1,
      'total': 4,
    },
  };
  final bytes = Uint8List.fromList(utf8.encode(jsonEncode(body)));
  return ExecutionSuccess(
    ResponseData(
      statusCode: path == '/v1/users' && r.method == HttpMethod.post ? 201 : 200,
      reason: path == '/v1/users' && r.method == HttpMethod.post ? 'Created' : 'OK',
      headers: const [
        ('content-type', 'application/json; charset=utf-8'),
        ('x-request-id', 'req_8f2a91'),
        ('cache-control', 'no-store'),
      ],
      cookies: const [],
      body: InMemoryBody(bytes),
      wireBytes: bytes.length,
      timing: const Timing(timeToFirstByte: Duration(milliseconds: 84), total: Duration(milliseconds: 112)),
      redirects: const [],
      finalUri: r.uri,
      method: r.method,
    ),
    startedAt: DateTime.now(),
    elapsed: const Duration(milliseconds: 112),
  );
}

class _Shot {
  _Shot(this.tester, this.c);

  final WidgetTester tester;
  final ProviderContainer c;

  String get project => c.read(projectIdProvider);

  Future<void> save(String name) async {
    await settle(tester);
    final boundary = tester.renderObject(find.byKey(_key)) as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_out/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  void go(String route) => GoRouter.of(tester.element(find.byType(Scaffold).first)).go(route);

  BuildContext get context => tester.element(find.byType(Scaffold).first);
}

void main() {
  setUpAll(_loadFonts);

  Future<_Shot> start(WidgetTester tester, {ThemeMode theme = ThemeMode.dark}) async {
    tester.view.physicalSize = _size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = memoryDb();
    final executor = FakeExecutor()..respond = _answer;
    final c = await tester.runAsync(
      () => testContainer(db, executor, overrides: [themeModeProvider.overrideWith(() => ThemeModeController(theme))]),
    );
    final shot = _Shot(tester, c!);
    await tester.runAsync(() => _seed(c));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const RepaintBoundary(key: _key, child: ReqlyApp()),
      ),
    );
    await settle(tester);
    addTearDown(() async {
      c.dispose();
      await tester.runAsync(db.close);
    });
    return shot;
  }

  Future<void> openAndSend(_Shot s, String name) async {
    final tree = await s.c.read(workspaceRepositoryProvider).watchTree(s.project).first;
    final row = tree.allRequests.firstWhere((r) => r.name == name);
    final spec = await s.c.read(workspaceRepositoryProvider).loadRequest(row.id);
    final tabs = s.c.read(tabsProvider.notifier)..openSaved(spec!);
    await settle(s.tester);
    await tabs.send(s.c.read(activeTabProvider)!.id);
    await settle(s.tester);
  }

  for (final theme in [ThemeMode.dark, ThemeMode.light]) {
    testWidgets('workspace (${theme.name})', variant: _mac, (tester) async {
      final s = await start(tester, theme: theme);
      await openAndSend(s, 'List users');
      await s.save('workspace-${theme.name}');
    });
  }

  testWidgets('command palette', variant: _mac, (tester) async {
    final s = await start(tester);
    await openAndSend(s, 'List users');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await settle(tester);
    await tester.enterText(find.byType(EditableText).last, 'user');
    await s.save('command-palette');
  });

  testWidgets('environments', variant: _mac, (tester) async {
    final s = await start(tester);
    s.go('/environments');
    await s.save('environments');
  });

  testWidgets('runner', variant: _mac, (tester) async {
    final s = await start(tester);
    final tree = await s.c.read(workspaceRepositoryProvider).watchTree(s.project).first;
    final folder = tree.folders.firstWhere((f) => f.collection.name == 'Auth flow').collection.id;
    final target = RunTarget.folder(folder);
    s.c.read(runnerProvider(target).notifier).configure((cfg) => cfg.copyWith(iterations: 3));
    s.go('/runner?folder=$folder');
    await settle(tester);
    await s.c.read(runnerProvider(target).notifier).run();
    await s.save('runner');
  });

  testWidgets('compare', variant: _mac, (tester) async {
    final s = await start(tester);
    await openAndSend(s, 'List users');
    final id = s.c.read(activeTabProvider)!.id;
    await s.c.read(tabsProvider.notifier).send(id);
    await settle(tester);
    // A second answer that differs: one user changed role, one more page.
    final executor = s.c.read(executorProvider) as FakeExecutor;
    executor.respond = (r) {
      final first = _answer(r) as ExecutionSuccess;
      final json = jsonDecode(utf8.decode((first.response.body as InMemoryBody).bytes)) as Map<String, Object?>;
      ((json['data'] as List).first as Map)['roles'] = ['admin'];
      json['total'] = 5;
      final bytes = Uint8List.fromList(utf8.encode(jsonEncode(json)));
      return ExecutionSuccess(
        first.response.withBody(InMemoryBody(bytes)),
        startedAt: DateTime.now(),
        elapsed: const Duration(milliseconds: 97),
      );
    };
    await s.c.read(tabsProvider.notifier).send(id);
    await settle(tester);
    unawaited(showCompareDialog(s.context, id));
    await s.save('compare');
  });

  testWidgets('generate code', variant: _mac, (tester) async {
    final s = await start(tester);
    await openAndSend(s, 'Create user');
    unawaited(showCodegenDialog(s.context, s.c.read(activeTabProvider)!.spec));
    await s.save('generate-code');
  });
}

Future<void> _seed(ProviderContainer c) async {
  final project = c.read(projectIdProvider);
  final repo = c.read(workspaceRepositoryProvider);
  final envs = c.read(environmentRepositoryProvider);
  const base = '{{baseUrl}}';

  final auth = await repo.createFolder(project, 'Auth flow');
  await repo.saveRequest(
    project,
    RequestSpec(
      name: 'Login',
      method: HttpMethod.post,
      url: '$base/v1/auth/login',
      collectionId: auth,
      headers: [KeyValue(key: 'Content-Type', value: 'application/json')],
      body: const JsonBody('{\n  "email": "ada@example.com",\n  "password": "{{password}}"\n}'),
      extractors: [Extractor(expression: r'$.token', variable: 'token', secret: true)],
    ),
  );
  await repo.saveRequest(
    project,
    RequestSpec(
      name: 'Who am I',
      url: '$base/v1/me',
      collectionId: auth,
      auth: const BearerAuth(token: '{{token}}'),
    ),
  );

  final users = await repo.createFolder(project, 'Users');
  await repo.saveRequest(
    project,
    RequestSpec(
      name: 'List users',
      url: '$base/v1/users?page=1&limit=20',
      params: [
        KeyValue(key: 'page', value: '1'),
        KeyValue(key: 'limit', value: '20'),
      ],
      collectionId: users,
      favorite: true,
      tags: const ['users'],
      auth: const BearerAuth(token: '{{token}}'),
      headers: [KeyValue(key: 'Accept', value: 'application/json')],
    ),
  );
  await repo.saveRequest(
    project,
    RequestSpec(
      name: 'Create user',
      method: HttpMethod.post,
      url: '$base/v1/users',
      collectionId: users,
      auth: const BearerAuth(token: '{{token}}'),
      headers: [KeyValue(key: 'Content-Type', value: 'application/json')],
      body: const JsonBody('{\n  "name": "Grace Hopper",\n  "role": "editor"\n}'),
    ),
  );
  await repo.saveRequest(
    project,
    RequestSpec(name: 'Delete user', method: HttpMethod.delete, url: '$base/v1/users/:id', collectionId: users),
  );
  final billing = await repo.createFolder(project, 'Billing');
  await repo.saveRequest(project, RequestSpec(name: 'List invoices', url: '$base/v1/invoices', collectionId: billing));
  await repo.saveRequest(
    project,
    RequestSpec(name: 'Refund', method: HttpMethod.patch, url: '$base/v1/invoices/:id/refund', collectionId: billing),
  );

  final dev = await envs.createEnvironment(project, 'Development');
  await envs.saveVariables(VarScope.environment, dev, [
    Variable(key: 'baseUrl', value: 'https://api.example.com'),
    Variable(key: 'password', value: 'correct-horse-battery', secret: true),
    Variable(key: 'token', value: 'eyJhbGciOiJIUzI1NiJ9.demo', secret: true),
    Variable(key: 'timeout', value: '30s'),
  ]);
  await envs.createEnvironment(project, 'Staging');
  await envs.createEnvironment(project, 'Production');
  await c.read(activeEnvironmentIdProvider.notifier).set(dev);
}
