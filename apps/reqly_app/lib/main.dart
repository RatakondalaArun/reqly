import 'package:material_ui/material_ui.dart';

import 'boot.dart';
import 'features/request/request_editor.dart';
import 'platform/bench.dart';
import 'platform/native_titlebar.dart';

Future<void> main() async {
  Bench.start();
  WidgetsFlutterBinding.ensureInitialized();
  final titlebar = setUpNativeTitlebar();
  // The launch screen draws at once; start-up runs behind it.
  runApp(ReqlyBoot(start: (progress) => startApp(progress, titlebar)));
  Bench.watch(urlFocusNode);
}
