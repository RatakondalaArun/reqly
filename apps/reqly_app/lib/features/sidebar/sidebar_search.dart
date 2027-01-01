import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/layout_controller.dart';

/// The text in the sidebar's search field. Shared by Collections and History.
class SidebarQueryController extends Notifier<String> {
  @override
  String build() => '';

  void set(String query) => state = query;

  void clear() => state = '';
}

final sidebarQueryProvider = NotifierProvider<SidebarQueryController, String>(SidebarQueryController.new);

/// The search field. ⌘F focuses it.
final sidebarSearchFocusNode = FocusNode(debugLabel: 'sidebar search');

/// The collections tree. Down arrow in the search field moves here.
final collectionsTreeFocusNode = FocusNode(debugLabel: 'tree');

/// Lower-case words of [query]; empty when it is blank.
List<String> searchWords(String query) =>
    query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList(growable: false);

/// True when every word appears in one of [fields], case ignored.
bool matchesWords(List<String> words, Iterable<String> fields) {
  if (words.isEmpty) return true;
  final hay = fields.join('\n').toLowerCase();
  return words.every(hay.contains);
}

/// True when any word appears in [text], case ignored.
bool mentionsAny(List<String> words, String text) {
  final lower = text.toLowerCase();
  return words.any(lower.contains);
}

/// Shows the sidebar if it is hidden and puts the caret in its search field.
void focusSidebarSearch(WidgetRef ref) {
  // Visible: focus now, so the next key typed lands in the field.
  if (!ref.read(windowLayoutProvider).sidebarHidden && sidebarSearchFocusNode.context != null) {
    sidebarSearchFocusNode.requestFocus();
    return;
  }
  ref.read(windowLayoutProvider.notifier).setSidebarHidden(false);
  WidgetsBinding.instance
    ..addPostFrameCallback((_) => sidebarSearchFocusNode.requestFocus())
    ..scheduleFrame();
}
