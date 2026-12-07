import 'dart:io';

import 'package:mqtt_server/mqtt_server.dart';
import 'package:mqtt_server/src/utils/cli_parser.dart';

/// Exit code used for CLI usage errors (unknown flag, missing value).
const int kExitCodeUsageError = 64;

void main(List<String> args) async {
  final result = parseArgs(args);

  if (result.help) {
    print(_usage());
    exit(0);
  }

  if (result.error != null) {
    stderr.writeln('Error: ${result.error}');
    print('');
    print(_usage());
    exit(kExitCodeUsageError);
  }

  try {
    final config = result.config;
    final broker = MqttBroker(config);

    // Seed the broker with the merged credentials (YAML + CLI users,
    // CLI wins per key — merging happened in parseArgs).
    for (final entry in config.credentials.entries) {
      broker.addCredentials(entry.key, entry.value);
    }

    await broker.start();

    print('Listening on ${config.host}:${config.port}');
    print('Press Ctrl+C to stop.');

    ProcessSignal.sigint.watch().listen((_) async {
      print('Shutting down broker...');
      await broker.stop();
      exit(0);
    });
  } on FormatException catch (e) {
    stderr.writeln('Error: ${e.message}');
    exit(1);
  } on FileSystemException catch (e) {
    stderr.writeln('Error: ${e.message} (${e.path ?? ''})');
    exit(1);
  } on ArgumentError catch (e) {
    stderr.writeln('Error: ${e.message}');
    exit(1);
  } catch (e) {
    stderr.writeln('Failed to start broker: $e');
    exit(1);
  }
}

String _usage() {
  return '''
Usage: dart run bin/mqtt_server.dart [options]

Options:
  -h, --help                     Print this usage information
  -c, --config <path>            YAML configuration file
  -H, --host <address>           Bind address (default: 0.0.0.0)
  -p, --port <port>              Listen port (default: 1883)
      --ssl                      Enable SSL/TLS
      --ssl-cert <path>          SSL certificate file path
      --ssl-key <path>           SSL private key file path
      --allow-anonymous          Allow anonymous connections (default: on)
      --no-allow-anonymous       Disable anonymous connections
      --auth-required            Require authentication (default: on)
      --no-auth-required         Disable authentication requirement
      --session-expiry <dur>     Session expiry (e.g. 1h, 30m, PT1H; default: 1h)
      --message-expiry <dur>     Message expiry (e.g. 1h, 5m, PT5M; default: 5m)
      --retry-interval <dur>     Retry interval (e.g. 1m, 60s; default: 1m)
      --enable-persistence       Enable session persistence (default: off)
      --no-enable-persistence    Disable session persistence
      --persistence-path <path>  Session persistence file path (default: mqtt_sessions.json)
  -u, --user <user:secret>       Add a user; repeatable. <secret> is a plaintext
                                 password or a sha256:hash. CLI users override
                                 credentials from the config file.

Examples:
  dart run bin/mqtt_server.dart
  dart run bin/mqtt_server.dart --config config/mqtt_server.yaml
  dart run bin/mqtt_server.dart -p 8883 -u admin:secret -u ops:sha256:abc...
''';
}
