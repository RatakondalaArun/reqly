import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:reqly_app/data/db/database.dart';
import 'package:reqly_app/data/repositories/repositories.dart';
import 'package:reqly_app/data/secrets/secret_store.dart';
import 'package:reqly_app/features/settings/about.dart';
import 'package:reqly_app/state/providers.dart';
import 'package:reqly_app/state/tabs_controller.dart';
import 'package:reqly_core/reqly_core.dart';

AppDatabase memoryDb() => AppDatabase(NativeDatabase.memory());

/// Answers every request with 200 and a JSON echo; records what it got.
class FakeExecutor implements RequestExecutor {
  final List<ResolvedRequest> sent = [];
  ExecutionOutcome Function(ResolvedRequest)? respond;

  @override
  Future<ExecutionOutcome> execute(ResolvedRequest request, {CancelToken? cancel}) async {
    sent.add(request);
    if (respond != null) return respond!(request);
    final body = Uint8List.fromList(utf8.encode('{"ok":true}'));
    return ExecutionSuccess(
      ResponseData(
        statusCode: 200,
        reason: 'OK',
        headers: const [('content-type', 'application/json')],
        cookies: const [],
        body: InMemoryBody(body),
        wireBytes: body.length,
        timing: const Timing(timeToFirstByte: Duration(milliseconds: 5), total: Duration(milliseconds: 8)),
        redirects: const [],
        finalUri: request.uri,
        method: request.method,
      ),
      startedAt: DateTime.now(),
      elapsed: const Duration(milliseconds: 8),
    );
  }

  @override
  void close() {}
}

Future<ProviderContainer> testContainer(
  AppDatabase db,
  RequestExecutor executor, {
  List<StoredTab> restored = const [],
  SecretStore? secrets,
  List<Override> overrides = const [],
}) async {
  final projectId = await WorkspaceRepository(db).ensureDefaultProject();
  return ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      projectIdProvider.overrideWith(() => ActiveProjectController(projectId)),
      executorProvider.overrideWithValue(executor),
      tabsProvider.overrideWith(() => TabsController(restored)),
      if (secrets != null) secretStoreProvider.overrideWithValue(secrets),
      updateNoteEnabledProvider.overrideWithValue(false),
      ...overrides,
    ],
  );
}

/// Runs a database call started inside the test's fake-async zone, pumping
/// until it finishes. Calling the database from `runAsync` while the app's
/// stream queries are live can deadlock.
Future<T> db0<T>(WidgetTester tester, Future<T> Function() body) async {
  T? value;
  Object? error;
  var done = false;
  unawaited(
    body().then(
      (v) {
        value = v;
        done = true;
      },
      onError: (Object e) {
        error = e;
        done = true;
      },
    ),
  );
  for (var i = 0; i < 200 && !done; i++) {
    await tester.pump(const Duration(milliseconds: 10));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
  }
  if (error != null) throw error!;
  if (!done) throw StateError('database call did not finish');
  return value as T;
}

/// pumpAndSettle with a cap, so repeating timers cannot hang a test.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
  }
}
