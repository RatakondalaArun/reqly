import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Thrown when the system keychain cannot be used.
class SecretStoreUnavailable implements Exception {
  const SecretStoreUnavailable(this.reason);

  final String reason;

  @override
  String toString() => 'The system keychain is not available ($reason).';
}

/// Where secret values live: the OS keychain in the app, memory in tests.
/// Keys are `reqly/var/<variableId>` and `reqly/req/<requestId>` (or
/// `reqly/tab/<tabId>`) for request-local secrets.
abstract class SecretBackend {
  Future<Map<String, String>> readAll();
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// macOS Keychain, Windows Credential Manager, Linux libsecret. Every value
/// lives in one item holding a JSON map: the classic macOS keychain cannot
/// list items with their data, and one item means one access prompt.
class KeychainBackend implements SecretBackend {
  KeychainBackend()
    : _storage = const FlutterSecureStorage(
        // The classic keychain works in the sandbox without a signing team.
        mOptions: MacOsOptions(usesDataProtectionKeychain: false, accountName: 'dev.reqly.app'),
      );

  final FlutterSecureStorage _storage;
  static const _item = 'reqly/secrets';
  Map<String, String>? _values;

  @override
  Future<Map<String, String>> readAll() async {
    final raw = await _storage.read(key: _item);
    final decoded = raw == null ? const <String, Object?>{} : jsonDecode(raw) as Map<String, Object?>;
    final values = {for (final e in decoded.entries) e.key: '${e.value}'};
    _values = values;
    return {...values};
  }

  Future<void> _store(Map<String, String> values) async {
    if (values.isEmpty) {
      await _storage.delete(key: _item);
    } else {
      await _storage.write(key: _item, value: jsonEncode(values));
    }
    _values = values;
  }

  @override
  Future<void> write(String key, String value) async {
    final values = {...(_values ?? await readAll()), key: value};
    await _store(values);
  }

  @override
  Future<void> delete(String key) async {
    final values = {...(_values ?? await readAll())}..remove(key);
    await _store(values);
  }
}

class MemoryBackend implements SecretBackend {
  MemoryBackend([Map<String, String>? initial]) : values = {...?initial};

  final Map<String, String> values;
  bool fail = false;

  @override
  Future<Map<String, String>> readAll() async {
    if (fail) throw const SecretStoreUnavailable('test');
    return {...values};
  }

  @override
  Future<void> write(String key, String value) async {
    if (fail) throw const SecretStoreUnavailable('test');
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// Secret values, read once from the backend and kept in memory while the
/// app runs, so building a request never waits for the keychain. Listeners
/// hear about every change. Values are never logged.
class SecretStore extends ChangeNotifier {
  SecretStore(this._backend);

  /// An in-memory store that is already loaded. For tests and defaults.
  SecretStore.memory([Map<String, String>? initial]) : _backend = MemoryBackend(initial), _loaded = true {
    _cache = {...?initial};
  }

  final SecretBackend _backend;

  /// Listeners are told in the zone the store was made in. Writes often
  /// happen inside a database transaction, whose zone dies when it commits;
  /// work a listener schedules from there (provider rebuilds that read the
  /// database) would then fail.
  final Zone _zone = Zone.current;
  Map<String, String> _cache = {};
  bool _available = true;
  bool _loaded = false;
  String? _error;

  /// Whether [load] has finished and the keychain could be read: only then
  /// can values be written without losing ones not read yet.
  bool get ready => _loaded && _available;

  bool get available => _available;
  String? get error => _error;

  static String variableKey(String variableId) => 'reqly/var/$variableId';
  static String requestKey(String requestId) => 'reqly/req/$requestId';
  static String tabKey(String tabId) => 'reqly/tab/$tabId';
  static const String proxyKey = 'reqly/proxy';

  /// Loads every value. On failure the store is marked unavailable.
  Future<void> load() async {
    try {
      _cache = await _backend.readAll();
      _available = true;
      _loaded = true;
      _error = null;
    } on Object catch (e) {
      _available = false;
      // The platform error text has no secret values in it.
      _error = e is SecretStoreUnavailable ? e.reason : e.runtimeType.toString();
    }
    _notify();
  }

  void _notify() => identical(Zone.current, _zone) ? notifyListeners() : _zone.run(notifyListeners);

  String? peek(String key) => _cache[key];

  Map<String, String> get snapshot => Map.unmodifiable(_cache);

  Future<void> write(String key, String value) async {
    if (!ready) throw SecretStoreUnavailable(_error ?? 'not loaded');
    if (_cache[key] == value) return;
    try {
      await _backend.write(key, value);
    } on Object catch (e) {
      throw SecretStoreUnavailable(e.runtimeType.toString());
    }
    _cache[key] = value;
    _notify();
  }

  Future<void> delete(String key) async {
    if (!ready || !_cache.containsKey(key)) return;
    _cache.remove(key);
    _notify();
    try {
      await _backend.delete(key);
    } on Object {
      // A leftover keychain item is harmless: nothing reads it again.
    }
  }

  Future<void> deleteAll(Iterable<String> keys) async {
    for (final k in keys.toList()) {
      await delete(k);
    }
  }
}
