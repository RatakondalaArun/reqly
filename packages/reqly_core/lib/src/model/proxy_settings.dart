import 'package:meta/meta.dart';

/// How requests reach the network.
@immutable
sealed class ProxyConfig {
  const ProxyConfig();

  /// For `HttpClient.findProxy`: `DIRECT` or `PROXY host:port`.
  String route(Uri uri);

  /// A cache key: clients are reused per distinct configuration.
  String get key;

  /// `host:port` of the proxy used for [uri], or null when direct.
  String? via(Uri uri) {
    final r = route(uri);
    return r.startsWith('PROXY ') ? r.substring(6).split(';').first.trim() : null;
  }
}

final class NoProxy extends ProxyConfig {
  const NoProxy();

  @override
  String route(Uri uri) => 'DIRECT';

  @override
  String get key => 'none';

  @override
  bool operator ==(Object other) => other is NoProxy;

  @override
  int get hashCode => 0;
}

/// `HTTPS_PROXY`, `HTTP_PROXY` and `NO_PROXY` from [environment] (upper or
/// lower case), as curl reads them.
final class SystemProxy extends ProxyConfig {
  const SystemProxy(this.environment);

  final Map<String, String> environment;

  String? _get(String name) => environment[name] ?? environment[name.toLowerCase()];

  @override
  String route(Uri uri) {
    final value = uri.scheme == 'https' ? _get('HTTPS_PROXY') : _get('HTTP_PROXY');
    if (value == null || value.trim().isEmpty) return 'DIRECT';
    if (bypasses(_get('NO_PROXY') ?? '', uri.host)) return 'DIRECT';
    final parsed = Uri.tryParse(value.contains('://') ? value.trim() : 'http://${value.trim()}');
    if (parsed == null || parsed.host.isEmpty) return 'DIRECT';
    return 'PROXY ${parsed.host}:${parsed.hasPort ? parsed.port : 80}';
  }

  @override
  String get key => 'system:${_get('HTTPS_PROXY')}|${_get('HTTP_PROXY')}|${_get('NO_PROXY')}';

  @override
  bool operator ==(Object other) => other is SystemProxy && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

final class ManualProxy extends ProxyConfig {
  const ManualProxy({
    required this.host,
    required this.port,
    this.username,
    this.password,
    this.bypass = const ['localhost', '127.0.0.1'],
  });

  final String host;
  final int port;
  final String? username;

  /// From the keychain; never stored with the other settings.
  final String? password;
  final List<String> bypass;

  @override
  String route(Uri uri) => bypasses(bypass.join(','), uri.host) ? 'DIRECT' : 'PROXY $host:$port';

  @override
  String get key => 'manual:$host:$port:${username ?? ''}:${password?.hashCode ?? 0}:${bypass.join(',')}';

  @override
  bool operator ==(Object other) => other is ManualProxy && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

/// True when [host] matches an entry of the comma-separated [list]: an exact
/// name, `*` for all, or a suffix written `.example.com` or `*.example.com`.
bool bypasses(String list, String host) {
  final h = host.toLowerCase();
  for (final raw in list.split(',')) {
    final entry = raw.trim().toLowerCase();
    if (entry.isEmpty) continue;
    if (entry == '*') return true;
    final suffix = entry.startsWith('*.') ? entry.substring(1) : (entry.startsWith('.') ? entry : null);
    if (suffix != null ? (h.endsWith(suffix) || h == suffix.substring(1)) : h == entry) return true;
  }
  return false;
}
