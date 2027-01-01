import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_app/app.dart';
import 'package:reqly_app/boot.dart';
import 'package:reqly_ui/reqly_ui.dart';

import 'helpers.dart';

void main() {
  Finder bar() => find.bySemanticsLabel('Loading Reqly');

  testWidgets('a fast start shows only the background, then the app', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = memoryDb();
    final container = await tester.runAsync(() => testContainer(db, FakeExecutor()));
    addTearDown(() async {
      container!.dispose();
      await tester.runAsync(db.close);
    });
    final done = Completer<ProviderContainer>();
    await tester.pumpWidget(ReqlyBoot(start: (_) => done.future));
    expect(find.byType(RqSplash), findsOneWidget);
    expect(find.byType(RqLogo), findsNothing);
    await tester.pump(const Duration(milliseconds: 200));
    done.complete(container);
    await settle(tester);
    expect(find.byType(RqSplash), findsNothing);
    expect(find.byType(ReqlyApp), findsOneWidget);
  });

  testWidgets('a slow start shows the logo, then what it waits for, then a way past the keychain', (tester) async {
    final done = Completer<ProviderContainer>();
    BootProgress? progress;
    await tester.pumpWidget(
      ReqlyBoot(
        start: (p) {
          progress = p;
          return done.future;
        },
      ),
    );
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.byType(RqLogo), findsOneWidget);
    expect(bar(), findsOneWidget);
    expect(find.text('Opening your workspace…'), findsNothing);

    await tester.pump(const Duration(milliseconds: 1100));
    expect(find.text('Opening your workspace…'), findsOneWidget);

    progress!.step.value = BootStep.keychain;
    await tester.pump();
    expect(find.text('Waiting for the system keychain…'), findsOneWidget);
    expect(find.text('Start without secrets'), findsNothing);

    await tester.pump(const Duration(seconds: 3));
    var skipped = false;
    unawaited(progress!.skipped.then((_) => skipped = true));
    await tester.tap(find.text('Start without secrets'));
    await tester.pump();
    expect(skipped, isTrue);

    // Past the keychain, the button goes away.
    progress!.step.value = BootStep.tabs;
    await tester.pump();
    expect(find.text('Start without secrets'), findsNothing);
    expect(find.text('Opening your workspace…'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a database failure says what happened and what to do', (tester) async {
    await tester.pumpWidget(ReqlyBoot(start: (_) async => throw StateError('SqliteException(5): database is locked')));
    await tester.pump();
    expect(find.text('Reqly could not open its database'), findsOneWidget);
    expect(find.textContaining('Another copy of Reqly may be using it'), findsOneWidget);
    expect(find.textContaining('database is locked'), findsOneWidget);
    expect(find.text('Show database folder'), findsOneWidget);
    expect(find.text('Quit'), findsOneWidget);
    expect(bar(), findsNothing);
    var copied = '';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = ((call.arguments as Map)['text'] as String?) ?? '';
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.tap(find.text('Copy details'));
    await tester.pump();
    expect(find.text('Copied'), findsOneWidget);
    expect(copied, contains('database is locked'));
  });

  testWidgets('a failure after the database is a general one, without the folder button', (tester) async {
    await tester.pumpWidget(
      ReqlyBoot(
        start: (p) async {
          p.step.value = BootStep.tabs;
          throw StateError('bad tab');
        },
      ),
    );
    await tester.pump();
    expect(find.text('Reqly could not start'), findsOneWidget);
    expect(find.text('Show database folder'), findsNothing);
  });
}
