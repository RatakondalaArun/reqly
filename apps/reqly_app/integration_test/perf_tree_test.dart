import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';

import 'support.dart';

/// 5,000 requests in 250 folders: scroll the whole tree, collapse and expand.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('5,000-request tree', (tester) async {
    final app = await TestApp.start(tester);
    await tester.runAsync(() async {
      await app.db.transaction(() async {
        String? folder;
        for (var i = 0; i < 5000; i++) {
          if (i % 20 == 0) folder = await app.workspace.createFolder(app.projectId, 'Folder ${i ~/ 20 + 1}');
          await app.workspace.saveRequest(
            app.projectId,
            RequestSpec(name: 'Request ${i + 1}', url: 'https://api.example.com/items/$i', collectionId: folder),
          );
        }
      });
    });
    await pumpUntil(tester, find.text('Folder 1'));
    final tree = find.byType(Scrollable).first;

    await binding.watchPerformance(() async {
      // Steady scrolling, about 4,000 px a second, as with a trackpad.
      for (var i = 0; i < 12; i++) {
        await tester.timedDrag(tree, const Offset(0, -2400), const Duration(milliseconds: 600));
        await tester.pumpAndSettle();
      }
      for (var i = 0; i < 12; i++) {
        await tester.timedDrag(tree, const Offset(0, 2400), const Duration(milliseconds: 600));
        await tester.pumpAndSettle();
      }
      // Collapse and expand the first folder a few times.
      for (var i = 0; i < 6; i++) {
        await tester.tap(find.text('Folder 1'));
        await tester.pumpAndSettle();
      }
    }, reportKey: 'tree');
    // A system accessibility client turns the semantics tree on, which costs
    // build time on every frame: record it next to the numbers.
    (binding.reportData!['tree'] as Map<String, dynamic>)['semantics_enabled'] =
        SemanticsBinding.instance.semanticsEnabled;
    await app.stop(tester);
  });
}
