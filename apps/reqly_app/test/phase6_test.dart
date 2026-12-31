import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:reqly_app/data/repositories/environment_repository.dart';
import 'package:reqly_app/data/secrets/secret_store.dart';
import 'package:reqly_app/data/settings/app_prefs.dart';
import 'package:reqly_app/features/chaining/extraction.dart';
import 'package:reqly_app/state/providers.dart';
import 'package:reqly_app/state/tabs_controller.dart';
import 'package:reqly_core/reqly_core.dart';

import 'helpers.dart';

ExecutionOutcome jsonResponse(ResolvedRequest request, String json, {int status = 200}) {
  final body = Uint8List.fromList(utf8.encode(json));
  return ExecutionSuccess(
    ResponseData(
      statusCode: status,
      reason: 'OK',
      headers: const [('content-type', 'application/json'), ('x-request-id', 'r-77')],
      cookies: const [],
      body: InMemoryBody(body),
      wireBytes: body.length,
      timing: const Timing(timeToFirstByte: Duration(milliseconds: 1), total: Duration(milliseconds: 2)),
      redirects: const [],
      finalUri: request.uri,
      method: request.method,
    ),
    startedAt: DateTime.now(),
    elapsed: const Duration(milliseconds: 2),
  );
}

void main() {
  group('favourites', () {
    test('the star is kept when an open tab with a stale spec saves', () async {
      final db = memoryDb();
      addTearDown(db.close);
      final c = await testContainer(db, FakeExecutor());
      addTearDown(c.dispose);
      final repo = c.read(workspaceRepositoryProvider);
      final project = c.read(projectIdProvider);
      final stored = await repo.saveRequest(project, RequestSpec(name: 'Login', url: 'https://x.dev'));
      final tabs = c.read(tabsProvider.notifier)..openSaved(stored);

      await repo.setFavorite(stored.id, true);
      c.read(tabsProvider.notifier).syncSaved((await repo.loadRequest(stored.id))!);
      expect(c.read(tabsProvider).active!.spec.favorite, isTrue);

      // A save from a spec that predates the star does not clear it.
      await repo.saveRequest(project, stored.copyWith(url: 'https://y.dev'));
      expect((await repo.requestRow(stored.id))!.favorite, isTrue);

      await repo.setFavorite(stored.id, false);
      expect((await repo.loadRequest(stored.id))!.favorite, isFalse);
      expect(tabs, isNotNull);
    });

    test('search finds favourites and requests in other projects, with their paths', () async {
      final db = memoryDb();
      addTearDown(db.close);
      final c = await testContainer(db, FakeExecutor());
      addTearDown(c.dispose);
      final repo = c.read(workspaceRepositoryProvider);
      final other = await c.read(projectRepositoryProvider).create('Billing');
      final folder = await repo.createFolder(other, 'Invoices');
      final sub = await repo.createFolder(other, 'Drafts', parentId: folder);
      final r = await repo.saveRequest(
        other,
        RequestSpec(name: 'List invoices', url: 'https://b.dev', collectionId: sub),
      );
      await repo.setFavorite(r.id, true);

      final index = await repo.searchIndex();
      final hit = index.requests.singleWhere((x) => x.row.id == r.id);
      expect(hit.projectName, 'Billing');
      expect(hit.folderPath, 'Invoices / Drafts');
      expect(hit.row.favorite, isTrue);
      expect(index.folders.singleWhere((f) => f.row.id == sub).parentPath, 'Invoices');
    });
  });

  group('settings', () {
    test('prefs round-trip and are saved', () async {
      const prefs = AppPrefs(
        timeoutMs: 5000,
        followRedirects: false,
        maxRedirects: 3,
        verifyTls: false,
        proxyMode: ProxyMode.manual,
        proxyHost: 'proxy.local',
        proxyPort: 3128,
        proxyUser: 'ada',
        proxyBypass: 'localhost, *.internal',
        hotkeyEnabled: true,
        hotkey: 'meta+shift+r',
      );
      expect(AppPrefs.parse(prefs.encode()).encode(), prefs.encode());
      expect(AppPrefs.parse('not json').encode(), const AppPrefs().encode());

      final db = memoryDb();
      addTearDown(db.close);
      final secrets = SecretStore.memory();
      final c = await testContainer(db, FakeExecutor(), secrets: secrets);
      addTearDown(c.dispose);
      await c.read(prefsProvider.notifier).set(prefs);
      await c.read(prefsProvider.notifier).setProxyPassword('pw-SECRET');
      final saved = await c.read(settingsRepositoryProvider).get(AppPrefs.settingKey);
      expect(AppPrefs.parse(saved).hotkey, 'meta+shift+r');
      // The proxy password is in the keychain, never in the settings table.
      expect(saved, isNot(contains('pw-SECRET')));
      expect(secrets.peek(SecretStore.proxyKey), 'pw-SECRET');

      final defaults = c.read(defaultSettingsProvider);
      expect(defaults.timeout, const Duration(milliseconds: 5000));
      expect(defaults.verifyTls, isFalse);
      expect(defaults.followRedirects, isFalse);
      final proxy = defaults.proxy as ManualProxy;
      expect(proxy.host, 'proxy.local');
      expect(proxy.password, 'pw-SECRET');
      expect(proxy.route(Uri.parse('https://api.internal/x')), 'DIRECT');
    });
  });

  group('extract rules after a send', () {
    test('set a variable in globals when no environment is active, and Undo puts it back', () async {
      final db = memoryDb();
      addTearDown(db.close);
      final executor = FakeExecutor()..respond = (r) => jsonResponse(r, '{"data":{"token":"tok-1"}}');
      final c = await testContainer(db, executor);
      addTearDown(c.dispose);
      final events = <ExtractionEvent?>[];
      c.listen(extractionEventProvider, (_, e) => events.add(e));
      final tabs = c.read(tabsProvider.notifier);
      final id = c.read(tabsProvider).active!.id;
      tabs.updateSpec(
        id,
        (s) => s.copyWith(
          url: 'https://x.dev/login',
          extractors: [
            Extractor(expression: r'$.data.token', variable: 'token'),
            Extractor(source: ExtractSource.header, expression: 'X-Request-Id', variable: 'rid'),
            Extractor(expression: r'$.missing', variable: 'nope'),
          ],
        ),
      );
      await tabs.send(id);

      final envs = c.read(environmentRepositoryProvider);
      final project = c.read(projectIdProvider);
      var globals = await envs.variables(VarScope.global, project);
      expect({for (final v in globals) v.key: v.value}, {'token': 'tok-1', 'rid': 'r-77'});

      final outcome = events.last!.outcome;
      expect(outcome.found.map((r) => r.rule.variable), ['token', 'rid']);
      expect(outcome.missed.single.rule.variable, 'nope');
      expect(outcome.targets.values.toSet(), {'Globals'});

      await c.read(extractionServiceProvider).undo(outcome);
      globals = await envs.variables(VarScope.global, project);
      expect(globals, isEmpty);
    });

    test('a secret rule stores the value in the keychain; 4xx responses run no rules', () async {
      final db = memoryDb();
      addTearDown(db.close);
      final secrets = SecretStore.memory();
      var status = 200;
      final executor = FakeExecutor()..respond = (r) => jsonResponse(r, '{"token":"tok-2"}', status: status);
      final c = await testContainer(db, executor, secrets: secrets);
      addTearDown(c.dispose);
      final tabs = c.read(tabsProvider.notifier);
      final id = c.read(tabsProvider).active!.id;
      tabs.updateSpec(
        id,
        (s) => s.copyWith(
          url: 'https://x.dev/login',
          extractors: [Extractor(expression: 'token', variable: 'token', secret: true)],
        ),
      );
      await tabs.send(id);
      final envs = c.read(environmentRepositoryProvider);
      final project = c.read(projectIdProvider);
      final row = (await db.select(db.variables).get()).single;
      expect(row.secret, isTrue);
      expect(row.value, isNot('tok-2'));
      expect(secrets.peek(SecretStore.variableKey(row.id)), 'tok-2');

      await envs.saveVariables(VarScope.global, project, const []);
      status = 401;
      await tabs.send(id);
      expect(await envs.variables(VarScope.global, project), isEmpty);
    });
  });

  test('a tab keeps its last 5 responses for Compare', () async {
    final db = memoryDb();
    addTearDown(db.close);
    var n = 0;
    final executor = FakeExecutor()..respond = (r) => jsonResponse(r, '{"n":${++n}}');
    final c = await testContainer(db, executor);
    addTearDown(c.dispose);
    final tabs = c.read(tabsProvider.notifier);
    final id = c.read(tabsProvider).active!.id;
    tabs.updateSpec(id, (s) => s.copyWith(url: 'https://x.dev'));
    for (var i = 0; i < 7; i++) {
      await tabs.send(id);
    }
    final kept = c.read(tabsProvider).active!.responses;
    expect(kept.map((s) => s.seq), [3, 4, 5, 6, 7]);

    final a = utf8.decode(await kept[3].response.body.readPrefix(1000));
    final b = utf8.decode(await kept[4].response.body.readPrefix(1000));
    final diff = LineDiff.diff(canonicalJson(a)!, canonicalJson(b)!);
    expect(LineDiff.stats(diff), (1, 1));
  });
}
