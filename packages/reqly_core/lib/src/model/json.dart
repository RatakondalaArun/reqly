/// Typed reads from decoded JSON maps. Wrong types read as null, never throw,
/// so stored or imported data with a missing field still loads.
extension JsonRead on Map<String, Object?> {
  String? str(String key) {
    final v = this[key];
    return v is String ? v : null;
  }

  int? integer(String key) {
    final v = this[key];
    if (v is int) return v;
    if (v is num) return v.toInt();
    return null;
  }

  bool? boolean(String key) {
    final v = this[key];
    return v is bool ? v : null;
  }

  Map<String, Object?>? obj(String key) {
    final v = this[key];
    if (v is Map) return v.cast<String, Object?>();
    return null;
  }

  List<Map<String, Object?>> mapList(String key) {
    final v = this[key];
    if (v is! List) return const [];
    return [
      for (final e in v)
        if (e is Map) e.cast<String, Object?>(),
    ];
  }

  List<String> strList(String key) {
    final v = this[key];
    if (v is! List) return const [];
    return [
      for (final e in v)
        if (e is String) e,
    ];
  }
}
