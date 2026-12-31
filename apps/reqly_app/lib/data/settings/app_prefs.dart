import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:reqly_core/reqly_core.dart';

enum ProxyMode { none, system, manual }

/// App-wide preferences from Settings, stored as one JSON value in
/// `app_settings` under [settingKey]. The proxy password is in the keychain.
@immutable
class AppPrefs {
  const AppPrefs({
    this.timeoutMs = 30000,
    this.followRedirects = true,
    this.maxRedirects = 5,
    this.verifyTls = true,
    this.proxyMode = ProxyMode.none,
    this.proxyHost = '',
    this.proxyPort = 8080,
    this.proxyUser = '',
    this.proxyBypass = 'localhost, 127.0.0.1',
    this.hotkeyEnabled = false,
    this.hotkey = defaultHotkey,
  });

  factory AppPrefs.parse(String? text) {
    if (text == null) return const AppPrefs();
    try {
      final j = (jsonDecode(text) as Map).cast<String, Object?>();
      const d = AppPrefs();
      int i(String k, int fallback) => (j[k] as num?)?.toInt() ?? fallback;
      bool b(String k, bool fallback) => j[k] as bool? ?? fallback;
      String s(String k, String fallback) => j[k] as String? ?? fallback;
      return AppPrefs(
        timeoutMs: i('timeoutMs', d.timeoutMs).clamp(100, 3600000),
        followRedirects: b('followRedirects', d.followRedirects),
        maxRedirects: i('maxRedirects', d.maxRedirects).clamp(0, 50),
        verifyTls: b('verifyTls', d.verifyTls),
        proxyMode: ProxyMode.values.asNameMap()[j['proxyMode']] ?? ProxyMode.none,
        proxyHost: s('proxyHost', ''),
        proxyPort: i('proxyPort', d.proxyPort).clamp(1, 65535),
        proxyUser: s('proxyUser', ''),
        proxyBypass: s('proxyBypass', d.proxyBypass),
        hotkeyEnabled: b('hotkeyEnabled', false),
        hotkey: s('hotkey', defaultHotkey),
      );
    } on Object {
      return const AppPrefs();
    }
  }

  static const settingKey = 'prefs';

  /// `ctrl+alt+space`: modifiers then key, joined with `+`.
  static const defaultHotkey = 'ctrl+alt+space';

  final int timeoutMs;
  final bool followRedirects;
  final int maxRedirects;
  final bool verifyTls;
  final ProxyMode proxyMode;
  final String proxyHost;
  final int proxyPort;
  final String proxyUser;
  final String proxyBypass;
  final bool hotkeyEnabled;
  final String hotkey;

  /// The executor's defaults. [proxyPassword] comes from the keychain and
  /// [environment] from the process, for the System proxy mode.
  EffectiveSettings effective({String? proxyPassword, Map<String, String> environment = const {}}) => EffectiveSettings(
    timeout: Duration(milliseconds: timeoutMs),
    followRedirects: followRedirects,
    maxRedirects: maxRedirects,
    verifyTls: verifyTls,
    proxy: switch (proxyMode) {
      ProxyMode.none => const NoProxy(),
      ProxyMode.system => SystemProxy(environment),
      ProxyMode.manual when proxyHost.trim().isEmpty => const NoProxy(),
      ProxyMode.manual => ManualProxy(
        host: proxyHost.trim(),
        port: proxyPort,
        username: proxyUser.trim().isEmpty ? null : proxyUser.trim(),
        password: proxyPassword,
        bypass: [
          for (final b in proxyBypass.split(','))
            if (b.trim().isNotEmpty) b.trim(),
        ],
      ),
    },
  );

  AppPrefs copyWith({
    int? timeoutMs,
    bool? followRedirects,
    int? maxRedirects,
    bool? verifyTls,
    ProxyMode? proxyMode,
    String? proxyHost,
    int? proxyPort,
    String? proxyUser,
    String? proxyBypass,
    bool? hotkeyEnabled,
    String? hotkey,
  }) => AppPrefs(
    timeoutMs: timeoutMs ?? this.timeoutMs,
    followRedirects: followRedirects ?? this.followRedirects,
    maxRedirects: maxRedirects ?? this.maxRedirects,
    verifyTls: verifyTls ?? this.verifyTls,
    proxyMode: proxyMode ?? this.proxyMode,
    proxyHost: proxyHost ?? this.proxyHost,
    proxyPort: proxyPort ?? this.proxyPort,
    proxyUser: proxyUser ?? this.proxyUser,
    proxyBypass: proxyBypass ?? this.proxyBypass,
    hotkeyEnabled: hotkeyEnabled ?? this.hotkeyEnabled,
    hotkey: hotkey ?? this.hotkey,
  );

  String encode() => jsonEncode({
    'timeoutMs': timeoutMs,
    'followRedirects': followRedirects,
    'maxRedirects': maxRedirects,
    'verifyTls': verifyTls,
    'proxyMode': proxyMode.name,
    'proxyHost': proxyHost,
    'proxyPort': proxyPort,
    'proxyUser': proxyUser,
    'proxyBypass': proxyBypass,
    'hotkeyEnabled': hotkeyEnabled,
    'hotkey': hotkey,
  });

  @override
  bool operator ==(Object other) => other is AppPrefs && other.encode() == encode();

  @override
  int get hashCode => encode().hashCode;
}
