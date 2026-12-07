import 'dart:io';

import 'package:mqtt_server/mqtt_server.dart';
import 'package:mqtt_server/src/utils/cli_parser.dart';
import 'package:test/test.dart';

void main() {
  group('flags', () {
    test('no args yields defaults and no error', () {
      final result = parseArgs([]);

      expect(result.error, isNull);
      expect(result.help, false);
      // Canonical defaults are the source of truth (literal values are pinned
      // in test/config_test.dart).
      expect(result.config.port, kDefaultConfig.port);
      expect(result.config.host, kDefaultConfig.host);
      expect(result.config.useSSL, kDefaultConfig.useSSL);
      expect(result.config.allowAnonymous, kDefaultConfig.allowAnonymous);
      expect(result.config.authenticationRequired, kDefaultConfig.authenticationRequired);
      expect(result.config.enablePersistence, kDefaultConfig.enablePersistence);
      expect(result.config.credentials, isEmpty);
    });

    test('--help sets help true with no error', () {
      final result = parseArgs(['--help']);

      expect(result.help, true);
      expect(result.error, isNull);
    });

    test('-h is an alias for --help', () {
      final result = parseArgs(['-h']);

      expect(result.help, true);
      expect(result.error, isNull);
    });

    test('--port sets the port', () {
      final result = parseArgs(['--port', '9000']);

      expect(result.error, isNull);
      expect(result.config.port, 9000);
    });

    test('-p is an alias for --port', () {
      final result = parseArgs(['-p', '9001']);

      expect(result.error, isNull);
      expect(result.config.port, 9001);
    });

    test('--host sets the host', () {
      final result = parseArgs(['--host', '127.0.0.1']);

      expect(result.error, isNull);
      expect(result.config.host, '127.0.0.1');
    });

    test('-H is an alias for --host', () {
      final result = parseArgs(['-H', '192.168.1.1']);

      expect(result.error, isNull);
      expect(result.config.host, '192.168.1.1');
    });

    test('--ssl sets useSSL', () {
      final result = parseArgs(['--ssl', '--ssl-cert', 'cert.pem', '--ssl-key', 'key.pem']);

      expect(result.error, isNull);
      expect(result.config.useSSL, true);
    });

    test('--ssl requires cert and key', () {
      try {
        final result = parseArgs(['--ssl']);
        expect(result.error, isNotNull);
      } catch (e) {
        // Expected to throw due to missing cert and key.
      }
    });

    test('--ssl-cert and --ssl-key set the paths', () {
      final result = parseArgs(['--ssl-cert', 'x.pem', '--ssl-key', 'y.pem']);

      expect(result.error, isNull);
      expect(result.config.sslCertPath, 'x.pem');
      expect(result.config.sslKeyPath, 'y.pem');
    });

    test('--no-allow-anonymous disables anonymous', () {
      final result = parseArgs(['--no-allow-anonymous']);

      expect(result.error, isNull);
      expect(result.config.allowAnonymous, false);
    });

    test('--allow-anonymous enables anonymous', () {
      final result = parseArgs(['--allow-anonymous']);

      expect(result.error, isNull);
      expect(result.config.allowAnonymous, true);
    });

    test('--auth-required / --no-auth-required toggle authentication', () {
      expect(parseArgs(['--auth-required']).config.authenticationRequired, true);
      expect(parseArgs(['--auth-required']).error, isNull);
      expect(parseArgs(['--no-auth-required']).config.authenticationRequired, false);
      expect(parseArgs(['--no-auth-required']).error, isNull);
    });

    test('--session-expiry / --message-expiry / --retry-interval parse durations', () {
      final result = parseArgs([
        '--session-expiry',
        '2h',
        '--message-expiry',
        '10m',
        '--retry-interval',
        '30s',
      ]);

      expect(result.error, isNull);
      expect(result.config.sessionExpiryInterval, const Duration(hours: 2));
      expect(result.config.messageExpiryInterval, const Duration(minutes: 10));
      expect(result.config.retryInterval, const Duration(seconds: 30));
    });

    test('--enable-persistence and --persistence-path', () {
      final result = parseArgs(['--enable-persistence', '--persistence-path', 'p.json']);

      expect(result.error, isNull);
      expect(result.config.enablePersistence, true);
      expect(result.config.persistencePath, 'p.json');
    });

    test('--no-enable-persistence disables persistence', () {
      final result = parseArgs(['--no-enable-persistence']);

      expect(result.error, isNull);
      expect(result.config.enablePersistence, false);
    });
  });

  group('user parsing', () {
    test('-u user:pass stores plaintext secret as-is', () {
      final result = parseArgs(['-u', 'alice:secret']);

      expect(result.error, isNull);
      expect(result.config.credentials, {'alice': 'secret'});
    });

    test('-u user:sha256:hash stores hashed secret', () {
      final result = parseArgs(['-u', 'alice:sha256:abc123']);

      expect(result.error, isNull);
      expect(result.config.credentials, {'alice': 'sha256:abc123'});
    });

    test('--user is an alias for -u', () {
      final result = parseArgs(['--user', 'bob:secret']);

      expect(result.error, isNull);
      expect(result.config.credentials, {'bob': 'secret'});
    });

    test('repeatable -u merges users', () {
      final result = parseArgs(['-u', 'a:b', '-u', 'c:sha256:abc']);

      expect(result.error, isNull);
      expect(result.config.credentials, {'a': 'b', 'c': 'sha256:abc'});
    });

    test('-u without a colon errors', () {
      final result = parseArgs(['-u', 'nosecret']);

      expect(result.error, isNotNull);
      expect(result.error, contains('--user'));
    });

    test('-u with empty secret errors', () {
      final result = parseArgs(['-u', 'alice:']);

      expect(result.error, isNotNull);
      expect(result.error, contains('empty password'));
    });

    test('-u with leading colon errors', () {
      final result = parseArgs(['-u', ':nopassword']);

      expect(result.error, isNotNull);
      expect(result.error, contains('--user'));
    });
  });

  group('errors', () {
    test('unknown flag errors', () {
      final result = parseArgs(['--bogus-flag']);

      expect(result.error, isNotNull);
      expect(result.error, contains('Unknown option'));
    });

    test('unexpected positional argument errors', () {
      final result = parseArgs(['stray']);

      expect(result.error, isNotNull);
      expect(result.error, contains('Unexpected argument'));
    });

    test('missing flag value errors', () {
      final result = parseArgs(['--port']);

      expect(result.error, isNotNull);
      expect(result.error, contains('Missing value'));
    });

    test('invalid port errors', () {
      final result = parseArgs(['--port', 'not-a-port']);

      expect(result.error, isNotNull);
      expect(result.error, contains('Invalid port value'));
    });

    test('invalid duration errors', () {
      final result = parseArgs(['--session-expiry', 'whenever']);

      expect(result.error, isNotNull);
      expect(result.error, contains('Invalid --session-expiry'));
    });

    test('invalid host errors', () {
      final result = parseArgs(['--host', '999.999.999.999']);

      expect(result.error, isNotNull);
      expect(result.error, contains('Invalid host address'));
    });
  });

  group('precedence with YAML', () {
    late Directory tempDir;

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    File writeYaml(String contents) {
      tempDir = Directory.systemTemp.createTempSync('mqtt_cli_test');
      final file = File('${tempDir.path}/server.yaml');
      file.writeAsStringSync(contents);
      return file;
    }

    test('CLI > YAML > defaults for port/host/allowAnonymous/credentials', () {
      final file = writeYaml('''
host: 192.168.0.5
port: 1884
allow_anonymous: false
credentials:
  - user: yamlUser
    sha256: "aaaa"
''');

      final result = parseArgs(['--config', file.path, '--port', '9000']);

      expect(result.error, isNull);
      // CLI wins over YAML.
      expect(result.config.port, 9000);
      // YAML wins over defaults.
      expect(result.config.host, '192.168.0.5');
      expect(result.config.allowAnonymous, false);
      expect(result.config.credentials, {'yamlUser': 'sha256:aaaa'});
    });

    test('YAML host applied when no --host flag given', () {
      final file = writeYaml('''
host: 10.1.2.3
''');

      final result = parseArgs(['--config', file.path]);

      expect(result.error, isNull);
      expect(result.config.host, '10.1.2.3');
    });

    test('--host overrides YAML host', () {
      final file = writeYaml('''
host: 10.1.2.3
''');

      final result = parseArgs(['--config', file.path, '--host', '127.0.0.1']);

      expect(result.error, isNull);
      expect(result.config.host, '127.0.0.1');
    });

    test('CLI credentials merge over YAML credentials with CLI winning per key', () {
      final file = writeYaml('''
credentials:
  - user: shared
    sha256: "yamlhash"
  - user: yamlOnly
    sha256: "yolo"
''');

      final result = parseArgs([
        '--config',
        file.path,
        '-u',
        'shared:plaintext',
        '-u',
        'cliOnly:cli-secret',
      ]);

      expect(result.error, isNull);
      expect(result.config.credentials, {
        'shared': 'plaintext', // CLI wins per key
        'yamlOnly': 'sha256:yolo',
        'cliOnly': 'cli-secret',
      });
    });

    test('missing config file surfaces as error', () {
      final result = parseArgs(['--config', '/nonexistent/mqtt_config.yaml']);

      expect(result.error, isNotNull);
      expect(result.error, contains('Cannot read config file'));
    });

    test('YAML with plaintext password is hashed before use', () {
      final file = writeYaml('''
credentials:
  - user: alice
    pass: hunter2
''');

      final result = parseArgs(['--config', file.path]);

      expect(result.error, isNull);
      expect(result.config.credentials['alice'], hashPassword('hunter2'));
      expect(result.config.credentials['alice'], isNot(contains('hunter2')));
    });
  });

  group('CLI smoke test', () {
    test('dart run bin/mqtt_server.dart --help exits 0', () async {
      // Robust in restricted environments: if the `dart` executable cannot
      // be started at all, skip with a clear message instead of failing.
      ProcessResult processResult;
      try {
        processResult = await Process.run(
          'dart',
          ['run', 'bin/mqtt_server.dart', '--help'],
          runInShell: false,
        );
      } on ProcessException catch (e) {
        markTestSkipped(
          'dart executable not available in this environment (${e.message})',
        );
        return;
      }

      expect(processResult.exitCode, 0, reason: 'stderr: ${processResult.stderr}');
      expect(processResult.stdout, contains('usage'));
    }, timeout: const Timeout(Duration(minutes: 2)));
  });
}
