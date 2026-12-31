import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_app/data/repositories/environment_repository.dart';
import 'package:reqly_app/data/repositories/transfer_repository.dart';
import 'package:reqly_app/features/request/request_editor.dart';
import 'package:reqly_app/features/runner/runner_controller.dart';
import 'package:reqly_app/features/shell/shortcut_map.dart';
import 'package:reqly_app/state/providers.dart';
import 'package:reqly_app/state/tabs_controller.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import 'support.dart';

/// The Phase 2–6 features end to end, in the real app on this OS with the
/// real HTTP client against a local server. CI runs this on macOS, Windows
/// and Linux.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late HttpServer server;
  late String base;
  final seen = <HttpRequest>[];
  final bodies = <String>[];

  setUp(() async {
    seen.clear();
    bodies.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      seen.add(req);
      bodies.add(await utf8.decodeStream(req));
      req.response.headers.contentType = ContentType.json;
      final n = seen.length;
      switch (req.uri.path) {
        case '/login':
          req.response.write(jsonEncode({'token': 'tok-$n'}));
        case '/me':
          final auth = req.headers.value('authorization');
          req.response.statusCode = auth == null ? 401 : 200;
          req.response.write(jsonEncode({'auth': auth, 'n': n}));
        default:
          req.response.write(jsonEncode({'path': req.uri.path, 'n': n}));
      }
      await req.response.close();
    });
  });
  tearDown(() => server.close(force: true));

  testWidgets('quick request: paste cURL, send, see the response, save it into a folder', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = await TestApp.start(tester);
    // An empty clipboard: the test neither reads nor depends on the real one.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final url = find.bySemanticsLabel('Request URL');
    await tester.enterText(
      find.byWidgetPredicate((w) => w is EditableText && identical(w.focusNode, urlFocusNode)),
      "curl -X POST '$base/items?x=1' -H 'X-Trace: abc' -d '{\"name\":\"a\"}'",
    );
    // The field reads the clipboard first (a real paste keeps newlines there).
    for (var i = 0; i < 100 && app.container.read(activeTabProvider)!.spec.method != HttpMethod.post; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    final tab = app.container.read(activeTabProvider)!;
    expect(tab.spec.method, HttpMethod.post);
    expect(tab.spec.headers.map((h) => h.key), contains('X-Trace'));
    expect(url, findsWidgets);

    await tester.tap(find.text('Send'));
    await pumpUntil(tester, find.byType(RqStatusBadge));
    expect(seen.single.method, 'POST');
    expect(seen.single.headers.value('x-trace'), 'abc');
    expect(jsonDecode(bodies.single), {'name': 'a'});
    expect(find.byWidgetPredicate((w) => w is RqStatusBadge && w.code == 200), findsOneWidget);

    final folder = await app.workspace.createFolder(app.projectId, 'Items');
    final spec = app.container.read(activeTabProvider)!.spec.copyWith(name: 'Create item', collectionId: folder);
    final stored = await app.workspace.saveRequest(app.projectId, spec);
    app.container.read(tabsProvider.notifier).markSaved(tab.id, stored);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Create item, POST request, 1 of 1'), findsOneWidget);
    semantics.dispose();
    await app.stop(tester);
  });

  testWidgets('an environment secret reaches the server; the URL bar never shows it', (tester) async {
    final app = await TestApp.start(tester);
    final envs = app.container.read(environmentRepositoryProvider);
    final dev = await envs.createEnvironment(app.projectId, 'Dev');
    await envs.saveVariables(VarScope.environment, dev, [
      Variable(key: 'base', value: base),
      Variable(key: 'token', value: 'tok-secret', secret: true),
    ]);
    await app.container.read(activeEnvironmentIdProvider.notifier).set(dev);
    final tabs = app.container.read(tabsProvider.notifier);
    final id = app.container.read(activeTabProvider)!.id;
    tabs.updateSpec(
      id,
      (s) => s.copyWith(
        url: '{{base}}/me',
        auth: const BearerAuth(token: '{{token}}'),
      ),
    );
    await tester.pumpAndSettle();
    await tabs.send(id);
    await pumpUntil(tester, find.byType(RqStatusBadge));
    expect(seen.single.headers.value('authorization'), 'Bearer tok-secret');
    expect(find.textContaining('tok-secret'), findsNothing);
    await app.stop(tester);
  });

  testWidgets('Postman import and export keep requests, and never export secrets by default', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = await TestApp.start(tester);
    final postman = jsonEncode({
      'info': {'name': 'Shop', 'schema': 'https://schema.getpostman.com/json/collection/v2.1.0/collection.json'},
      'item': [
        {
          'name': 'List',
          'request': {'method': 'GET', 'url': '$base/list'},
        },
      ],
      'variable': [
        {'key': 'apiKey', 'value': 'k-123', 'type': 'secret'},
      ],
    });
    await app.container
        .read(transferRepositoryProvider)
        .apply(importText(postman), ImportTarget.project(app.projectId));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Shop, folder, 1 of 1'), findsOneWidget);
    expect(seen, isEmpty, reason: 'imported requests are never sent on their own');

    final bundle = await app.container.read(transferRepositoryProvider).exportProject(app.projectId);
    final out = PostmanCollectionExporter.export(bundle);
    expect(out, contains('$base/list'));
    expect(out, isNot(contains('k-123')));
    semantics.dispose();
    await app.stop(tester);
  });

  testWidgets('the runner chains a token from one request into the next', (tester) async {
    final app = await TestApp.start(tester);
    final folder = await app.workspace.createFolder(app.projectId, 'Auth');
    await app.workspace.saveRequest(
      app.projectId,
      RequestSpec(
        name: 'Login',
        method: HttpMethod.post,
        url: '$base/login',
        collectionId: folder,
        extractors: [Extractor(variable: 'token', expression: r'$.token', target: ExtractTarget.globals)],
      ),
    );
    await app.workspace.saveRequest(
      app.projectId,
      RequestSpec(
        name: 'Me',
        url: '$base/me',
        collectionId: folder,
        auth: const BearerAuth(token: '{{token}}'),
      ),
    );
    final target = RunTarget.folder(folder);
    await app.container.read(runnerProvider(target).notifier).run();
    final rows = app.container.read(runnerProvider(target)).rows;
    expect(rows.map((r) => r.passed), [true, true]);
    expect(seen.last.headers.value('authorization'), 'Bearer tok-1');
    await app.stop(tester);
  });

  testWidgets('code generation and Compare open from the request', (tester) async {
    final app = await TestApp.start(tester);
    final tabs = app.container.read(tabsProvider.notifier);
    final id = app.container.read(activeTabProvider)!.id;
    tabs.updateSpec(id, (s) => s.copyWith(url: '$base/n'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip(keys('Generate code (⌥⌘C)')));
    await tester.pumpAndSettle();
    expect(find.textContaining('curl'), findsWidgets);
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();

    for (var i = 0; i < 2; i++) {
      await tabs.send(id);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Compare'));
    await tester.pumpAndSettle();
    expect(find.byType(RqDiffView), findsOneWidget);
    await app.stop(tester);
  });
}
