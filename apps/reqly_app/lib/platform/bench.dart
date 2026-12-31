import 'dart:async';
import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';

import '../data/db/database.dart';
import '../data/repositories/repositories.dart';

/// Start-up measurement for `tool/bench.dart`. Off unless the process is
/// started with `REQLY_BENCH=1`. In bench mode the app uses its own database
/// (`reqly-bench`) and an in-memory secret store, so a run never touches the
/// user's data or keychain. It only prints; nothing else changes.
abstract final class Bench {
  static final bool enabled = Platform.environment['REQLY_BENCH'] == '1';

  /// Requests to seed into the bench database (`REQLY_BENCH_SEED`), in folders of 20.
  static final int seed = int.tryParse(Platform.environment['REQLY_BENCH_SEED'] ?? '') ?? 0;

  static final Stopwatch _clock = Stopwatch();
  static var _reported = false;

  static void start() {
    if (enabled) _clock.start();
  }

  static String get databaseName => enabled ? 'reqly-bench' : 'reqly';

  /// Fills the bench database up to [seed] requests on first use.
  static Future<void> seedIfNeeded(AppDatabase db, String projectId) async {
    if (!enabled || seed <= 0) return;
    final repo = WorkspaceRepository(db);
    final have = (await db.select(db.requests).get()).length;
    if (have >= seed) return;
    await db.transaction(() async {
      String? folder;
      for (var i = have; i < seed; i++) {
        if (i % 20 == 0) folder = await repo.createFolder(projectId, 'Folder ${i ~/ 20 + 1}');
        await repo.saveRequest(
          projectId,
          RequestSpec(
            name: 'Request ${i + 1}',
            method: HttpMethod.values[i % HttpMethod.values.length],
            url: 'https://api.example.com/items/${i + 1}',
            collectionId: folder,
          ),
        );
      }
    });
  }

  /// Prints the start-up time once [focus] has focus and that frame is on
  /// screen, then the resident memory after 10 s idle.
  static void watch(FocusNode focus) {
    if (!enabled) return;
    void check() {
      if (_reported || !focus.hasFocus) return;
      _reported = true;
      focus.removeListener(check);
      SchedulerBinding.instance.addPostFrameCallback((_) {
        SchedulerBinding.instance.endOfFrame.then((_) {
          stdout.writeln('REQLY_BENCH first_frame_ms=${_clock.elapsedMilliseconds}');
          Timer(const Duration(seconds: 10), () {
            stdout.writeln('REQLY_BENCH idle_rss_bytes=${ProcessInfo.currentRss}');
          });
        });
      });
      SchedulerBinding.instance.scheduleFrame();
    }

    focus.addListener(check);
    check();
  }
}
