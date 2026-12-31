import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reqly_core/reqly_core.dart';

/// Response bodies over 20 MB are spilled to files in [dir]. This deletes a
/// file as soon as no tab or runner row holds its response, everything this
/// session made on exit, and files left by earlier sessions at launch.
class BodyFiles {
  BodyFiles(this.dir);

  final Directory dir;
  final _owners = <String, Set<String>>{};
  final _known = <String>{};

  /// Says which responses [owner] (a tab, a runner) still holds.
  void hold(String owner, Iterable<ResponseData?> responses) {
    final paths = {
      for (final r in responses)
        if (r?.body case FileBody(:final path)) path,
    };
    if (paths.isEmpty) {
      if (_owners.remove(owner) == null) return;
    } else {
      _owners[owner] = paths;
      _known.addAll(paths);
    }
    _sweep();
  }

  void release(String owner) {
    if (_owners.remove(owner) != null) _sweep();
  }

  Set<String> get held => {for (final p in _owners.values) ...p};

  void _sweep() {
    final keep = held;
    for (final path in _known.difference(keep).toList()) {
      _known.remove(path);
      _delete(path);
    }
  }

  /// Deletes every file this session made.
  void deleteAll() {
    _owners.clear();
    _sweep();
  }

  /// Deletes body files older than [age], left by sessions that did not exit
  /// cleanly. Younger files may belong to another running window.
  Future<int> cleanOld({Duration age = const Duration(hours: 24)}) async {
    if (!dir.existsSync()) return 0;
    var removed = 0;
    final limit = DateTime.now().subtract(age);
    await for (final e in dir.list()) {
      if (e is File && e.path.contains('reqly-body-') && e.statSync().modified.isBefore(limit)) {
        _delete(e.path);
        removed++;
      }
    }
    return removed;
  }

  static void _delete(String path) {
    try {
      File(path).deleteSync();
    } on FileSystemException {
      // Already gone.
    }
  }
}

final bodyFilesProvider = Provider<BodyFiles>((ref) {
  final dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}reqly-bodies');
  try {
    dir.createSync(recursive: true);
  } on FileSystemException {
    // The executor falls back to the system temp folder.
  }
  return BodyFiles(dir);
});
