import 'dart:io';

import 'config.dart';

/// Result of [parseArgs]: the effective config (defaults < YAML < CLI),
/// whether `--help` was requested, and the first error message (if any).
///
/// Only one of [help] and [error] is meaningful at a time: when [help] is
/// true the [config] holds built-in defaults, and when [error] is non-null
/// the [config] may be partially populated and should not be used.
typedef ParseArgsResult = ({MqttBrokerConfig config, bool help, String? error});

/// Parses CLI [args] into an effective [MqttBrokerConfig].
///
/// Precedence: CLI flags > YAML config file > built-in defaults.
///
/// Credentials are merged into the returned config's [MqttBrokerConfig.credentials]:
/// YAML credentials first (hashed on load by [loadYamlConfig]), then CLI
/// `-u user:secret` users (CLI wins per username). CLI secrets are kept
/// as-is (plaintext or `sha256:`-prefixed hash).
///
/// Never throws: parsing problems are surfaced via [ParseArgsResult.error]
/// (except for YAML load failures, which are converted to error strings
/// with the same messages the CLI has always used).
ParseArgsResult parseArgs(List<String> args) {
  bool help = false;
  String? configPath;
  String? host;
  int? port;
  bool? ssl;
  String? sslCert;
  String? sslKey;
  bool? allowAnonymous;
  bool? authRequired;
  Duration? sessionExpiry;
  Duration? messageExpiry;
  Duration? retryInterval;
  bool? enablePersistence;
  String? persistencePath;
  final users = <String, String>{};
  String? error;

  // Simple positional scan; value-taking flags consume their value.
  final valueFlags = <String>[
    '--config',
    '-c',
    '--host',
    '-H',
    '--port',
    '-p',
    '--ssl-cert',
    '--ssl-key',
    '--session-expiry',
    '--message-expiry',
    '--retry-interval',
    '--persistence-path',
    '--user',
    '-u',
  ];

  var i = 0;
  while (i < args.length) {
    final arg = args[i];
    if (arg == '--help' || arg == '-h') {
      help = true;
      i++;
      continue;
    }
    if (arg == '--ssl') {
      ssl = true;
      i++;
      continue;
    }
    if (arg == '--allow-anonymous') {
      allowAnonymous = true;
      i++;
      continue;
    }
    if (arg == '--no-allow-anonymous') {
      allowAnonymous = false;
      i++;
      continue;
    }
    if (arg == '--auth-required') {
      authRequired = true;
      i++;
      continue;
    }
    if (arg == '--no-auth-required') {
      authRequired = false;
      i++;
      continue;
    }
    if (arg == '--enable-persistence') {
      enablePersistence = true;
      i++;
      continue;
    }
    if (arg == '--no-enable-persistence') {
      enablePersistence = false;
      i++;
      continue;
    }
    if (valueFlags.contains(arg)) {
      // Handled below.
    } else if (arg.startsWith('-')) {
      error ??= 'Unknown option: $arg';
      i++;
      continue;
    } else {
      error ??= 'Unexpected argument: $arg';
      i++;
      continue;
    }
    if (i + 1 >= args.length) {
      error ??= 'Missing value for $arg';
      i++;
      continue;
    }
    final value = args[i + 1];
    switch (arg) {
      case '--config':
      case '-c':
        configPath = value;
      case '--host':
      case '-H':
        host = value;
      case '--port':
      case '-p':
        port = int.tryParse(value);
        if (port == null) error ??= 'Invalid port value: $value';
      case '--ssl-cert':
        sslCert = value;
      case '--ssl-key':
        sslKey = value;
      case '--session-expiry':
        try {
          sessionExpiry = parseDuration(value);
        } on FormatException catch (e) {
          error ??= 'Invalid --session-expiry: ${e.message}';
        }
      case '--message-expiry':
        try {
          messageExpiry = parseDuration(value);
        } on FormatException catch (e) {
          error ??= 'Invalid --message-expiry: ${e.message}';
        }
      case '--retry-interval':
        try {
          retryInterval = parseDuration(value);
        } on FormatException catch (e) {
          error ??= 'Invalid --retry-interval: ${e.message}';
        }
      case '--persistence-path':
        persistencePath = value;
      case '--user':
      case '-u':
        final sep = value.indexOf(':');
        if (sep <= 0) {
          error ??=
              'Invalid --user value: $value (expected username:password or username:sha256:hash)';
        } else {
          final user = value.substring(0, sep);
          final secret = value.substring(sep + 1);
          if (secret.isEmpty) {
            error ??= 'Invalid --user value: $value (empty password)';
          } else {
            users[user] = secret;
          }
        }
    }
    i += 2;
  }

  MqttBrokerConfig? yaml;
  if (configPath != null && error == null) {
    try {
      yaml = loadYamlConfig(configPath);
    } on FormatException catch (e) {
      error ??= 'Invalid config file: ${e.message}';
    } on FileSystemException catch (e) {
      error ??= 'Cannot read config file: ${e.message}';
    }
  }

  // Apply CLI overrides on top of the YAML config (which itself sits on
  // top of the defaults). Each override is only applied when the user
  // actually passed the flag, so unspecified flags keep their YAML (or
  // default) values.
  var config = yaml ?? kDefaultConfig;
  config = config.copyWith(
    host: host,
    port: port,
    useSSL: ssl,
    sslCertPath: sslCert,
    sslKeyPath: sslKey,
    allowAnonymous: allowAnonymous,
    authenticationRequired: authRequired,
    sessionExpiryInterval: sessionExpiry,
    messageExpiryInterval: messageExpiry,
    retryInterval: retryInterval,
    enablePersistence: enablePersistence,
    persistencePath: persistencePath,
  );

  // Credentials merge key-by-key with CLI users winning, matching the old
  // overlay loop.
  if (users.isNotEmpty) {
    config = config.copyWith(credentials: {...config.credentials, ...users});
  }

  // Validate host early so bad values surface before start().
  if (error == null && InternetAddress.tryParse(config.host) == null) {
    error = 'Invalid host address: ${config.host}';
  }

  return (config: config, help: help, error: error);
}
