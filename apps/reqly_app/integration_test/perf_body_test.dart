import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:reqly_app/state/tabs_controller.dart';
import 'package:reqly_ui/reqly_ui.dart';

import 'support.dart';

/// A 20 MB JSON response: time from Send to the Pretty view, and frame times.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('20 MB JSON response', (tester) async {
    final body = StringBuffer('[');
    var i = 0;
    while (body.length < 20 * 1024 * 1024) {
      if (i > 0) body.write(',');
      body.write('{"id":$i,"name":"Item $i","tags":["a","b"],"price":${i * 3 % 997}.5,"active":${i.isEven}}');
      i++;
    }
    body.write(']');
    final bytes = Uint8List.fromList(body.toString().codeUnits);
    final server = await tester.runAsync(() => HttpServer.bind(InternetAddress.loopbackIPv4, 0));
    server!.listen((req) {
      req.response
        ..headers.contentType = ContentType.json
        ..contentLength = bytes.length
        ..add(bytes)
        ..close();
    });

    final app = await TestApp.start(tester);
    final tabs = app.container.read(tabsProvider.notifier);
    final id = app.container.read(tabsProvider).active!.id;
    tabs.updateSpec(id, (s) => s.copyWith(url: 'http://127.0.0.1:${server.port}/big'));
    await tester.pump();

    final clock = Stopwatch();
    await binding.watchPerformance(() async {
      clock.start();
      await tester.runAsync(() => tabs.send(id));
      await pumpUntil(tester, find.byType(RqCodeView));
      // The first lines are on screen.
      await pumpUntil(
        tester,
        find.byWidgetPredicate((w) => w is RqCodeView && w.text.startsWith('[\n  {')),
        timeout: const Duration(seconds: 60),
      );
      clock.stop();
      for (var k = 0; k < 30; k++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }, reportKey: 'body');
    binding.reportData!['body_to_pretty_ms'] = clock.elapsedMilliseconds;
    binding.reportData!['body_bytes'] = bytes.length;
    await app.stop(tester);
    await server.close(force: true);
  });
}
