import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_app/app.dart';
import 'package:reqly_app/app_version.dart';
import 'package:reqly_app/data/changelog.dart';
import 'package:reqly_ui/reqly_ui.dart';

import 'helpers.dart';

void main() {
  test('parses releases, sections, continued items and links; skips an empty Unreleased', () {
    final releases = parseChangelog('''
# Changelog

Intro with a [link](https://x).

## [Unreleased]

## [1.1.0] - 2027-02-01

### Added

- One
  continued here.
- Two with [a link](https://example.com) and `code`.

### Fixed

- Three

## [1.0.0] - 2027-01-01

- Plain item
''');
    expect(releases.map((r) => r.version), ['1.1.0', '1.0.0']);
    expect(releases.first.date, '2027-02-01');
    expect(releases.first.sections.map((s) => s.title), ['Added', 'Fixed']);
    expect(releases.first.sections.first.items, ['One continued here.', 'Two with a link and `code`.']);
    expect(releases.last.sections.single.title, 'Changes');
  });

  test('an Unreleased section with items is kept', () {
    final releases = parseChangelog('## [Unreleased]\n\n### Added\n\n- Soon\n');
    expect(releases.single.version, 'Unreleased');
  });

  // Paths are relative to apps/reqly_app, where `flutter test` runs.
  test('the version matches pubspec.yaml and has a CHANGELOG section', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final m = RegExp(r'^version:\s*([^+\s]+)\+(\d+)', multiLine: true).firstMatch(pubspec)!;
    expect(appVersion, m[1], reason: 'update lib/app_version.dart with pubspec.yaml');
    expect(appBuild, int.parse(m[2]!));
    final releases = parseChangelog(File('../../CHANGELOG.md').readAsStringSync());
    expect(releases.map((r) => r.version), contains(appVersion), reason: 'add a CHANGELOG.md section for it');
  });

  test("the app's copy of CHANGELOG.md is up to date", () {
    expect(
      File('assets/CHANGELOG.md').readAsStringSync(),
      File('../../CHANGELOG.md').readAsStringSync(),
      reason: 'run make changelog',
    );
  });

  testWidgets('the status bar shows the version and opens what is new', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = memoryDb();
    final container = await tester.runAsync(() => testContainer(db, FakeExecutor()));
    addTearDown(() async {
      container!.dispose();
      await tester.runAsync(db.close);
    });
    await tester.pumpWidget(UncontrolledProviderScope(container: container!, child: const ReqlyApp()));
    await settle(tester);
    await tester.tap(find.text('v$appVersion'));
    await tester.runAsync(() => container.read(changelogProvider.future));
    await settle(tester);
    expect(find.text("What's new in Reqly"), findsOneWidget);
    expect(find.byType(RqChangelogView), findsOneWidget);
    expect(find.text('Installed'), findsOneWidget);
  });
}
