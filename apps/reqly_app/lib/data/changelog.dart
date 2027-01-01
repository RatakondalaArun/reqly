import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reqly_ui/reqly_ui.dart';

/// Reads a Keep a Changelog file: `## [version] - date` releases, `### Added`
/// sections and `- ` items (indented lines continue the item). Links keep
/// their text; an empty Unreleased section is left out.
List<RqChangelogRelease> parseChangelog(String text) {
  final releases = <RqChangelogRelease>[];
  String? version;
  String? date;
  var sections = <RqChangelogSection>[];
  String? section;
  var items = <String>[];

  void endSection() {
    if (section != null && items.isNotEmpty) sections.add(RqChangelogSection(section!, items));
    section = null;
    items = [];
  }

  void endRelease() {
    endSection();
    if (version != null && (sections.isNotEmpty || version!.toLowerCase() != 'unreleased')) {
      releases.add(RqChangelogRelease(version!, date: date, sections: sections));
    }
    version = null;
    date = null;
    sections = [];
  }

  final heading = RegExp(r'^##\s+\[?([^\]\s]+)\]?(?:\s+-\s+(\S+))?');
  final link = RegExp(r'\[([^\]]+)\]\([^)]*\)');
  String clean(String s) => s.replaceAllMapped(link, (m) => m[1]!).replaceAll('**', '').trim();

  for (final line in text.split('\n')) {
    if (line.startsWith('## ')) {
      endRelease();
      final m = heading.firstMatch(line);
      version = m?[1];
      date = m?[2];
    } else if (version == null) {
      continue;
    } else if (line.startsWith('### ')) {
      endSection();
      section = line.substring(4).trim();
    } else if (line.startsWith('- ') || line.startsWith('* ')) {
      section ??= 'Changes';
      items.add(clean(line.substring(2)));
    } else if (line.startsWith('  ') && items.isNotEmpty && line.trim().isNotEmpty) {
      items[items.length - 1] = '${items.last} ${clean(line)}';
    }
  }
  endRelease();
  return releases;
}

/// The bundled changelog, a copy of the repository's CHANGELOG.md.
final changelogProvider = FutureProvider<List<RqChangelogRelease>>(
  (ref) async => parseChangelog(await rootBundle.loadString('assets/CHANGELOG.md')),
);
