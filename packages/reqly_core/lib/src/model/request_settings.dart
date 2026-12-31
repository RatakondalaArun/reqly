import 'package:meta/meta.dart';

import 'json.dart';

/// Per-request transport settings. A null field inherits the app default.
@immutable
class RequestSettings {
  const RequestSettings({this.timeoutMs, this.followRedirects, this.maxRedirects, this.verifyTls});

  factory RequestSettings.fromJson(Map<String, Object?>? json) {
    if (json == null) return const RequestSettings();
    return RequestSettings(
      timeoutMs: json.integer('timeoutMs'),
      followRedirects: json.boolean('followRedirects'),
      maxRedirects: json.integer('maxRedirects'),
      verifyTls: json.boolean('verifyTls'),
    );
  }

  final int? timeoutMs;
  final bool? followRedirects;
  final int? maxRedirects;
  final bool? verifyTls;

  RequestSettings copyWith({int? timeoutMs, bool? followRedirects, int? maxRedirects, bool? verifyTls}) =>
      RequestSettings(
        timeoutMs: timeoutMs ?? this.timeoutMs,
        followRedirects: followRedirects ?? this.followRedirects,
        maxRedirects: maxRedirects ?? this.maxRedirects,
        verifyTls: verifyTls ?? this.verifyTls,
      );

  /// Fills every null field from [defaults].
  EffectiveSettings resolve(EffectiveSettings defaults) => EffectiveSettings(
    timeout: timeoutMs != null ? Duration(milliseconds: timeoutMs!) : defaults.timeout,
    followRedirects: followRedirects ?? defaults.followRedirects,
    maxRedirects: maxRedirects ?? defaults.maxRedirects,
    verifyTls: verifyTls ?? defaults.verifyTls,
    maxInMemoryBytes: defaults.maxInMemoryBytes,
    maxBodyBytes: defaults.maxBodyBytes,
  );

  Map<String, Object?> toJson() => {
    if (timeoutMs != null) 'timeoutMs': timeoutMs,
    if (followRedirects != null) 'followRedirects': followRedirects,
    if (maxRedirects != null) 'maxRedirects': maxRedirects,
    if (verifyTls != null) 'verifyTls': verifyTls,
  };

  @override
  bool operator ==(Object other) =>
      other is RequestSettings &&
      other.timeoutMs == timeoutMs &&
      other.followRedirects == followRedirects &&
      other.maxRedirects == maxRedirects &&
      other.verifyTls == verifyTls;

  @override
  int get hashCode => Object.hash(timeoutMs, followRedirects, maxRedirects, verifyTls);
}

/// Fully resolved settings handed to the executor.
@immutable
class EffectiveSettings {
  const EffectiveSettings({
    this.timeout = const Duration(seconds: 30),
    this.followRedirects = true,
    this.maxRedirects = 5,
    this.verifyTls = true,
    this.maxInMemoryBytes = 20 * 1024 * 1024,
    this.maxBodyBytes = 500 * 1024 * 1024,
  });

  final Duration timeout;
  final bool followRedirects;
  final int maxRedirects;
  final bool verifyTls;

  /// Bodies larger than this are written to a temporary file.
  final int maxInMemoryBytes;

  /// Bodies larger than this abort the request with a `tooLarge` error.
  final int maxBodyBytes;
}
