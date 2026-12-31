import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A file the user picked: its name, size and a way to read it.
class PickedFile {
  const PickedFile(this.name, this.size, this.read);

  final String name;
  final int size;
  final Future<String> Function() read;
}

/// The system Open and Save dialogs. Replaced with a fake in tests.
abstract class FileAccess {
  Future<PickedFile?> pickImportFile();

  /// Asks where to save; null when cancelled.
  Future<String?> saveLocation(String suggestedName);

  Future<void> writeText(String path, String text);
}

class SystemFileAccess implements FileAccess {
  const SystemFileAccess();

  static const _types = [
    XTypeGroup(label: 'Collections and specs', extensions: ['json', 'yaml', 'yml']),
  ];

  @override
  Future<PickedFile?> pickImportFile() async {
    final file = await openFile(acceptedTypeGroups: _types);
    if (file == null) return null;
    return PickedFile(file.name, await file.length(), file.readAsString);
  }

  @override
  Future<String?> saveLocation(String suggestedName) async =>
      (await getSaveLocation(suggestedName: suggestedName, acceptedTypeGroups: _types))?.path;

  @override
  Future<void> writeText(String path, String text) => File(path).writeAsString(text, flush: true);
}

final fileAccessProvider = Provider<FileAccess>((ref) => const SystemFileAccess());
