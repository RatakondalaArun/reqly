// Start-up benchmark for a Reqly release build.
//
//   dart tool/bench.dart [--runs 5] [--seed 5000] [--out build/bench/startup.json]
//
// Launches the release binary with REQLY_BENCH=1 (its own database and an
// in-memory secret store), reads the REQLY_BENCH lines it prints, and reports
// the median start-up time (exec to URL field focused and painted, measured
// here and inside the app) and the memory after 10 s idle.
//
// Memory is reported twice. idle_rss_mb is the resident set: it counts system
// libraries shared with every other app and the window's drawing surfaces,
// so it moves with the display the window opens on. idle_footprint_mb is the
// app's own memory, the figure Activity Monitor (macOS) shows; on Linux it is
// the proportional set size (PSS), on Windows the private working set.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

String binary() {
  const app = 'apps/reqly_app/build';
  if (Platform.isMacOS) return '$app/macos/Build/Products/Release/Reqly.app/Contents/MacOS/Reqly';
  if (Platform.isWindows) return '$app\\windows\\x64\\runner\\Release\\reqly.exe';
  final arch = Process.runSync('uname', ['-m']).stdout.toString().trim() == 'aarch64' ? 'arm64' : 'x64';
  return '$app/linux/$arch/release/bundle/reqly';
}

Future<Map<String, int>> launch(String exe, int seed) async {
  final clock = Stopwatch()..start();
  final p = await Process.start(exe, const [], environment: {'REQLY_BENCH': '1', 'REQLY_BENCH_SEED': '$seed'});
  final out = <String, int>{};
  final done = Completer<void>();
  p.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
    final m = RegExp(r'REQLY_BENCH (\w+)=(\d+)').firstMatch(line);
    if (m == null) return;
    out[m.group(1)!] = int.parse(m.group(2)!);
    if (m.group(1) == 'first_frame_ms') out['exec_to_frame_ms'] = clock.elapsedMilliseconds;
    if (m.group(1) == 'idle_rss_bytes' && !done.isCompleted) {
      final footprint = footprintBytes(p.pid);
      if (footprint != null) out['idle_footprint_bytes'] = footprint;
      done.complete();
    }
  });
  unawaited(p.stderr.drain<void>());
  await done.future.timeout(const Duration(seconds: 90), onTimeout: () => stderr.writeln('timed out: $out'));
  p.kill();
  await p.exitCode;
  return out;
}

/// The process's own memory: see the header. Null when it cannot be read.
int? footprintBytes(int pid) {
  try {
    if (Platform.isMacOS) {
      final text = Process.runSync('vmmap', ['--summary', '$pid']).stdout.toString();
      final m = RegExp(r'Physical footprint:\s+([\d.]+)([KMG])').firstMatch(text);
      if (m == null) return null;
      final unit = {'K': 1 << 10, 'M': 1 << 20, 'G': 1 << 30}[m.group(2)]!;
      return (double.parse(m.group(1)!) * unit).round();
    }
    if (Platform.isLinux) {
      final text = File('/proc/$pid/smaps_rollup').readAsStringSync();
      final kb = RegExp(r'^Pss:\s+(\d+) kB', multiLine: true).firstMatch(text)?.group(1);
      return kb == null ? null : int.parse(kb) * 1024;
    }
    if (Platform.isWindows) {
      final text = Process.runSync('powershell', [
        '-NoProfile',
        '-Command',
        '(Get-Process -Id $pid).PrivateMemorySize64',
      ]).stdout.toString().trim();
      return int.tryParse(text);
    }
  } on Object {
    return null;
  }
  return null;
}

int median(List<int> xs) => (xs..sort())[xs.length ~/ 2];

Future<void> main(List<String> args) async {
  String arg(String name, String fallback) {
    final i = args.indexOf('--$name');
    return i >= 0 && i + 1 < args.length ? args[i + 1] : fallback;
  }

  final runs = int.parse(arg('runs', '5'));
  final out = arg('out', 'build/bench/startup.json');
  final exe = binary();
  if (!File(exe).existsSync()) {
    stderr.writeln('No release build at $exe. Run: make build');
    exit(1);
  }
  final result = <String, Object>{};
  for (final seed in [0, int.parse(arg('seed', '5000'))]) {
    await launch(exe, seed); // first launch seeds the database and warms the OS cache
    final samples = [for (var i = 0; i < runs; i++) await launch(exe, seed)];
    List<int> all(String k) => [
      for (final s in samples)
        if (s[k] != null) s[k]!,
    ];
    result['seed$seed'] = {
      'exec_to_frame_ms': median(all('exec_to_frame_ms')),
      'in_app_first_frame_ms': median(all('first_frame_ms')),
      'idle_rss_mb': (median(all('idle_rss_bytes')) / (1024 * 1024)).round(),
      if (all('idle_footprint_bytes').isNotEmpty)
        'idle_footprint_mb': (median(all('idle_footprint_bytes')) / (1024 * 1024)).round(),
      'runs': runs,
    };
    stdout.writeln('seed $seed: ${result['seed$seed']}');
  }
  result['os'] = '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
  result['date'] = DateTime.now().toIso8601String().substring(0, 10);
  File(out)
    ..createSync(recursive: true)
    ..writeAsStringSync(const JsonEncoder.withIndent('  ').convert(result));
  stdout.writeln('Wrote $out');
}
