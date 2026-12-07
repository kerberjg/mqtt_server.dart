import 'dart:io';

import 'package:yaml/yaml.dart';

import 'credential_hashing.dart';

// TODO(kerberjg): rewrite this insane behemoth with Crystallis

/// The canonical default configuration instance.
///
/// This is the source of truth for all built-in defaults (host `0.0.0.0`,
/// port 1883, session expiry 1h, etc.). Use it as the base of merge chains:
/// `kDefaultConfig.merge(yaml).merge(cli)`.
const kDefaultConfig = MqttBrokerConfig(
  host: '0.0.0.0',
  port: 1883,
  useSSL: false,
  sslCertPath: null,
  sslKeyPath: null,
  allowAnonymous: true,
  authenticationRequired: true,
  sessionExpiryInterval: Duration(hours: 1),
  messageExpiryInterval: Duration(minutes: 5),
  enablePersistence: false,
  persistencePath: 'mqtt_sessions.json',
  retryInterval: Duration(minutes: 1),
  credentials: <String, String>{},
);

/// Unified configuration for the MQTT broker.
///
/// Fields are stored as nullable: a `null` value means "unset". Public
/// getters fall back to the corresponding value in [kDefaultConfig] when a
/// field is unset, so reading a getter always yields a meaningful value.
/// [merge] and [copyWith] only consider explicitly-set (non-null) fields,
/// so unset fields are never clobbered by defaults during merge chains.
///
/// Credential values in [credentials] are always stored as sha256 hashes;
/// plaintext passwords are hashed on load (see [loadYamlConfig]).
class MqttBrokerConfig {
  final String? _host;
  final int? _port;
  final bool? _useSSL;
  final String? _sslCertPath;
  final String? _sslKeyPath;
  final bool? _allowAnonymous;
  final bool? _authenticationRequired;
  final Duration? _sessionExpiryInterval;
  final Duration? _messageExpiryInterval;
  final bool? _enablePersistence;
  final String? _persistencePath;
  final Duration? _retryInterval;
  final Map<String, String>? _credentials;

  /// Bind host. Defaults to `'0.0.0.0'`.
  String get host => _host ?? kDefaultConfig._host!;

  /// Bind port. Defaults to 1883.
  int get port => _port ?? kDefaultConfig._port!;

  /// Whether SSL/TLS is enabled. Defaults to false.
  bool get useSSL => _useSSL ?? kDefaultConfig._useSSL!;

  /// Path to the SSL certificate file (required when SSL is enabled).
  String? get sslCertPath => _sslCertPath ?? kDefaultConfig._sslCertPath;

  /// Path to the SSL key file (required when SSL is enabled).
  String? get sslKeyPath => _sslKeyPath ?? kDefaultConfig._sslKeyPath;

  /// Whether anonymous connections are allowed. Defaults to true.
  bool get allowAnonymous => _allowAnonymous ?? kDefaultConfig._allowAnonymous!;

  /// Whether authentication is required. Defaults to true.
  bool get authenticationRequired =>
      _authenticationRequired ?? kDefaultConfig._authenticationRequired!;

  /// Session expiry interval. Defaults to one hour.
  Duration get sessionExpiryInterval =>
      _sessionExpiryInterval ?? kDefaultConfig._sessionExpiryInterval!;

  /// Message expiry interval. Defaults to five minutes.
  Duration get messageExpiryInterval =>
      _messageExpiryInterval ?? kDefaultConfig._messageExpiryInterval!;

  /// Whether session persistence is enabled. Defaults to false.
  bool get enablePersistence => _enablePersistence ?? kDefaultConfig._enablePersistence!;

  /// Path to the session persistence file.
  /// Defaults to `'mqtt_sessions.json'`.
  String get persistencePath => _persistencePath ?? kDefaultConfig._persistencePath!;

  /// Retry interval for pending messages. Defaults to one minute.
  Duration get retryInterval => _retryInterval ?? kDefaultConfig._retryInterval!;

  /// Credentials map keyed by username. Values are ALWAYS stored as
  /// `sha256:`-prefixed hashes (plaintext passwords are hashed on load).
  /// Defaults to an empty map.
  Map<String, String> get credentials => _credentials ?? kDefaultConfig._credentials!;

  const MqttBrokerConfig({
    String? host,
    int? port,
    bool? useSSL,
    String? sslCertPath,
    String? sslKeyPath,
    bool? allowAnonymous,
    bool? authenticationRequired,
    Duration? sessionExpiryInterval,
    Duration? messageExpiryInterval,
    bool? enablePersistence,
    String? persistencePath,
    Duration? retryInterval,
    Map<String, String>? credentials,
  }) : _host = host,
       _port = port,
       _useSSL = useSSL,
       _sslCertPath = sslCertPath,
       _sslKeyPath = sslKeyPath,
       _allowAnonymous = allowAnonymous,
       _authenticationRequired = authenticationRequired,
       _sessionExpiryInterval = sessionExpiryInterval,
       _messageExpiryInterval = messageExpiryInterval,
       _enablePersistence = enablePersistence,
       _persistencePath = persistencePath,
       _retryInterval = retryInterval,
       _credentials = credentials,
       assert(
         useSSL != true || (sslCertPath != null && sslKeyPath != null),
         'SSL requires both certificate and key',
       );

  /// Returns a new config where every field explicitly set in [other] wins;
  /// unset (null) fields in [other] keep this config's values. Credentials
  /// maps are merged key-by-key with [other] winning per key.
  ///
  /// Per-field decisions use [other]'s real (nullable) fields, so unset
  /// fields in [other] never clobber this config's values with defaults.
  ///
  /// Returns `this` when [other] is null, so chains like
  /// `const MqttBrokerConfig().merge(yaml).merge(cli)` work naturally.
  MqttBrokerConfig merge(MqttBrokerConfig? other) {
    if (other == null) return this;
    return MqttBrokerConfig(
      host: other._host ?? _host,
      port: other._port ?? _port,
      useSSL: other._useSSL ?? _useSSL,
      sslCertPath: other._sslCertPath ?? _sslCertPath,
      sslKeyPath: other._sslKeyPath ?? _sslKeyPath,
      allowAnonymous: other._allowAnonymous ?? _allowAnonymous,
      authenticationRequired: other._authenticationRequired ?? _authenticationRequired,
      sessionExpiryInterval: other._sessionExpiryInterval ?? _sessionExpiryInterval,
      messageExpiryInterval: other._messageExpiryInterval ?? _messageExpiryInterval,
      enablePersistence: other._enablePersistence ?? _enablePersistence,
      persistencePath: other._persistencePath ?? _persistencePath,
      retryInterval: other._retryInterval ?? _retryInterval,
      credentials: {...?_credentials, ...?other._credentials},
    );
  }

  /// Creates a copy of this config with the given fields replaced.
  ///
  /// A `null` argument means "leave unchanged": unset fields keep falling
  /// through to [kDefaultConfig] via the getters.
  MqttBrokerConfig copyWith({
    String? host,
    int? port,
    bool? useSSL,
    String? sslCertPath,
    String? sslKeyPath,
    bool? allowAnonymous,
    Duration? sessionExpiryInterval,
    Duration? messageExpiryInterval,
    bool? enablePersistence,
    bool? authenticationRequired,
    String? persistencePath,
    Duration? retryInterval,
    Map<String, String>? credentials,
  }) {
    return MqttBrokerConfig(
      host: host ?? _host,
      port: port ?? _port,
      useSSL: useSSL ?? _useSSL,
      sslCertPath: sslCertPath ?? _sslCertPath,
      sslKeyPath: sslKeyPath ?? _sslKeyPath,
      allowAnonymous: allowAnonymous ?? _allowAnonymous,
      authenticationRequired: authenticationRequired ?? _authenticationRequired,
      sessionExpiryInterval: sessionExpiryInterval ?? _sessionExpiryInterval,
      messageExpiryInterval: messageExpiryInterval ?? _messageExpiryInterval,
      enablePersistence: enablePersistence ?? _enablePersistence,
      persistencePath: persistencePath ?? _persistencePath,
      retryInterval: retryInterval ?? _retryInterval,
      credentials: credentials ?? _credentials,
    );
  }
}

/// Parses a duration from a config value.
///
/// Accepts shorthand like `1h`, `30m`, `24h`, `90s` (units `ms`, `s`, `m`,
/// `h`, `d`), ISO-8601 durations (e.g. `PT1H`, `PT30M`), a bare integer
/// (interpreted as seconds), or any format `Duration.parse` accepts.
///
/// Throws a [FormatException] if the value cannot be parsed.
Duration? parseDuration(Object? value) {
  if (value is Duration) return value;
  if (value is int) return Duration(seconds: value);
  if (value == null) return null;
  if (value is String && value.trim().isEmpty) return null;

  final raw = value.toString().trim();
  if (raw.isEmpty) {
    throw FormatException('Invalid duration value: $value');
  }

  // Shorthand: 1h, 30m, 90s, 500ms, 2d (case-insensitive).
  final shorthand = RegExp(r'^(\d+)\s*(ms|s|m|h|d)$', caseSensitive: false);
  final match = shorthand.firstMatch(raw);
  if (match != null) {
    final amount = int.parse(match.group(1)!);
    switch (match.group(2)!.toLowerCase()) {
      case 'ms':
        return Duration(milliseconds: amount);
      case 's':
        return Duration(seconds: amount);
      case 'm':
        return Duration(minutes: amount);
      case 'h':
        return Duration(hours: amount);
      case 'd':
        return Duration(days: amount);
    }
  }

  // ISO-8601 duration (e.g. 'PT1H', 'PT30M', 'PT1H30M', 'PT90S').
  final iso = RegExp(
    r'^P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+(?:\.\d+)?)S)?)?$',
    caseSensitive: false,
  );
  final isoMatch = iso.firstMatch(raw);
  if (isoMatch != null && raw.toUpperCase().startsWith('P')) {
    final days = int.tryParse(isoMatch.group(1) ?? '0') ?? 0;
    final hours = int.tryParse(isoMatch.group(2) ?? '0') ?? 0;
    final minutes = int.tryParse(isoMatch.group(3) ?? '0') ?? 0;
    final seconds = double.tryParse(isoMatch.group(4) ?? '0') ?? 0;
    return Duration(
      days: days,
      hours: hours,
      minutes: minutes,
      seconds: seconds.round(),
    );
  }

  // Bare integer: seconds.
  final seconds = int.tryParse(raw);
  if (seconds != null) return Duration(seconds: seconds);

  // 'HH:MM:SS' style (e.g. '01:00:00').
  final parts = raw.split(':');
  if (parts.length == 2 || parts.length == 3) {
    final numbers = parts.map((p) => int.tryParse(p.trim())).toList();
    if (!numbers.contains(null)) {
      final ints = numbers.cast<int>();
      if (ints.length == 2) {
        return Duration(hours: ints[0], minutes: ints[1]);
      }
      return Duration(hours: ints[0], minutes: ints[1], seconds: ints[2]);
    }
  }

  throw FormatException('Invalid duration value: $value');
}

/// Parses and validates an MQTT server configuration from a plain map
/// (as produced by converting a parsed YAML document to Dart maps).
///
/// Plaintext credentials (entries with a `pass` key) are hashed with SHA256
/// and [warn] is invoked with a warning; the plaintext is never logged.
/// Already-hashed entries (`sha256:`-prefixed) are kept as-is (normalized to
/// carry the `sha256:` prefix). When [warn] is null, the warning is printed.
///
/// Throws a [FormatException] on invalid values (host, port, durations,
/// booleans, credential entries).
MqttBrokerConfig parseConfigFromMap(
  Map<String, dynamic> root, {
  void Function(String)? warn,
}) {
  final host = _parseOptionalString(root['host'], 'host') ?? kDefaultConfig.host;
  if (host.isNotEmpty && InternetAddress.tryParse(host) == null) {
    throw FormatException('Invalid host value: $host');
  }

  return MqttBrokerConfig(
    host: host,
    port: _parseInt(root['port'], kDefaultConfig.port, 'port'),
    useSSL: _parseBool(root['use_ssl'], kDefaultConfig.useSSL, 'use_ssl'),
    sslCertPath: _parseOptionalString(root['ssl_cert_path'], 'ssl_cert_path'),
    sslKeyPath: _parseOptionalString(root['ssl_key_path'], 'ssl_key_path'),
    allowAnonymous: _parseBool(
      root['allow_anonymous'],
      kDefaultConfig.allowAnonymous,
      'allow_anonymous',
    ),
    authenticationRequired: _parseBool(
      root['authentication_required'],
      kDefaultConfig.authenticationRequired,
      'authentication_required',
    ),
    sessionExpiryInterval: _parseDurationOr(
      root['session_expiry_interval'],
      kDefaultConfig.sessionExpiryInterval,
      'session_expiry_interval',
    ),
    messageExpiryInterval: _parseDurationOr(
      root['message_expiry_interval'],
      kDefaultConfig.messageExpiryInterval,
      'message_expiry_interval',
    ),
    retryInterval: _parseDurationOr(
      root['retry_interval'],
      kDefaultConfig.retryInterval,
      'retry_interval',
    ),
    enablePersistence: _parseBool(
      root['enable_persistence'],
      kDefaultConfig.enablePersistence,
      'enable_persistence',
    ),
    persistencePath:
        _parseOptionalString(root['persistence_path'], 'persistence_path') ??
        kDefaultConfig.persistencePath,
    credentials: _parseCredentials(root['credentials'], warn),
  );
}

/// Parses and validates an MQTT server configuration from a YAML string.
///
/// See [parseConfigFromMap] for validation and credential handling rules.
MqttBrokerConfig loadYamlConfigFromString(String yamlText, {void Function(String)? warn}) {
  final doc = loadYaml(yamlText);

  final root = <String, dynamic>{};
  if (doc != null) {
    if (doc is! YamlMap) {
      throw FormatException('Config root must be a YAML map');
    }
    doc.forEach((key, value) {
      root[key.toString()] = _convertYamlValue(value);
    });
  }

  return parseConfigFromMap(root, warn: warn);
}

/// Loads and validates an MQTT server configuration from a YAML file at
/// [path].
///
/// Plaintext credentials (entries with a `pass` key) are hashed with
/// SHA256 on load and a warning is printed; the plaintext is never logged.
/// Already-hashed entries (`sha256:`-prefixed) are kept as-is.
MqttBrokerConfig loadYamlConfig(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    throw FileSystemException('Config file not found', path);
  }

  return loadYamlConfigFromString(file.readAsStringSync());
}

Object? _convertYamlValue(Object? value) {
  if (value is YamlMap) {
    final result = <String, dynamic>{};
    value.forEach((key, v) {
      result[key.toString()] = _convertYamlValue(v);
    });
    return result;
  }
  if (value is YamlList) {
    return value.map(_convertYamlValue).toList();
  }
  return value;
}

Map<String, String> _parseCredentials(Object? raw, void Function(String)? warn) {
  final result = <String, String>{};
  if (raw == null) return result;

  if (raw is! List) {
    throw FormatException('credentials must be a list of maps');
  }

  void emitWarning(String message) {
    if (warn != null) {
      warn(message);
    } else {
      print(message);
    }
  }

  for (final entry in raw) {
    if (entry is! Map) {
      throw FormatException('Each credential entry must be a map');
    }

    final keys = entry.keys.map((k) => k.toString()).toList();
    final hasPass = keys.contains('pass');
    final hasSha = keys.contains('sha256');

    if (hasPass == hasSha) {
      throw FormatException(
        'Each credential entry must have exactly one of "pass" or "sha256"',
      );
    }

    final user = entry['user']?.toString();
    if (user == null || user.isEmpty) {
      throw FormatException('Each credential entry must have a "user" key');
    }

    if (hasPass) {
      final plain = entry['pass']?.toString();
      if (plain == null || plain.isEmpty) {
        throw FormatException('Credential entry for user "$user" has an empty password');
      }
      // Hash plaintext on load; never log the plaintext itself.
      emitWarning(
        "[config] WARNING: plaintext password for user '$user' converted to SHA256 hash.",
      );
      result[user] = hashPassword(plain);
    } else {
      final hashed = entry['sha256']?.toString();
      if (hashed == null || hashed.isEmpty) {
        throw FormatException('Credential entry for user "$user" has an empty sha256 value');
      }
      result[user] = hashed.startsWith(sha256Prefix) ? hashed : '$sha256Prefix$hashed';
    }
  }

  return result;
}

int _parseInt(Object? value, int defaultValue, String key) {
  if (value == null) return defaultValue;
  if (value is int) return value;
  final parsed = int.tryParse(value.toString());
  if (parsed == null) {
    throw FormatException('Invalid int value for "$key": $value');
  }
  return parsed;
}

bool _parseBool(Object? value, bool defaultValue, String key) {
  if (value == null) return defaultValue;
  if (value is bool) return value;
  final raw = value.toString().toLowerCase();
  if (raw == 'true') return true;
  if (raw == 'false') return false;
  throw FormatException('Invalid bool value for "$key": $value');
}

String? _parseOptionalString(Object? value, String key) {
  if (value == null) return null;
  final raw = value.toString();
  return raw.isEmpty ? null : raw;
}

Duration _parseDurationOr(Object? value, Duration defaultValue, String key) {
  if (value == null) return defaultValue;
  final parsed = parseDuration(value);
  if (parsed == null) return defaultValue;
  return parsed;
}
