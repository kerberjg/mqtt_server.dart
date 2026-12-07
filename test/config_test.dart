import 'dart:io';

import 'package:mqtt_server/mqtt_server.dart';
import 'package:test/test.dart';

void main() {
  group('MqttBrokerConfig defaults', () {
    test('const constructor with no args yields the canonical defaults', () {
      const config = MqttBrokerConfig();

      // All getters must agree with the source of truth.
      expect(config.host, kDefaultConfig.host);
      expect(config.port, kDefaultConfig.port);
      expect(config.useSSL, kDefaultConfig.useSSL);
      expect(config.allowAnonymous, kDefaultConfig.allowAnonymous);
      expect(config.authenticationRequired, kDefaultConfig.authenticationRequired);
      expect(config.sessionExpiryInterval, kDefaultConfig.sessionExpiryInterval);
      expect(config.messageExpiryInterval, kDefaultConfig.messageExpiryInterval);
      expect(config.retryInterval, kDefaultConfig.retryInterval);
      expect(config.enablePersistence, kDefaultConfig.enablePersistence);
      expect(config.persistencePath, kDefaultConfig.persistencePath);
      expect(config.credentials, kDefaultConfig.credentials);
      expect(config.sslCertPath, isNull);
      expect(config.sslKeyPath, isNull);
    });

    test('explicit constructor values override defaults via getters', () {
      const config = MqttBrokerConfig(
        host: '127.0.0.1',
        port: 9000,
        useSSL: true,
        sslCertPath: 'cert.pem',
        sslKeyPath: 'key.pem',
        allowAnonymous: false,
        authenticationRequired: false,
        sessionExpiryInterval: Duration(minutes: 30),
        messageExpiryInterval: Duration(seconds: 10),
        retryInterval: Duration(seconds: 5),
        enablePersistence: true,
        persistencePath: 'custom.json',
        credentials: {'alice': 'sha256:abc'},
      );

      expect(config.host, '127.0.0.1');
      expect(config.port, 9000);
      expect(config.useSSL, true);
      expect(config.allowAnonymous, false);
      expect(config.authenticationRequired, false);
      expect(config.sessionExpiryInterval, const Duration(minutes: 30));
      expect(config.messageExpiryInterval, const Duration(seconds: 10));
      expect(config.retryInterval, const Duration(seconds: 5));
      expect(config.enablePersistence, true);
      expect(config.persistencePath, 'custom.json');
      expect(config.credentials, {'alice': 'sha256:abc'});
    });

    test('copyWith replaces only the given fields', () {
      const original = MqttBrokerConfig(host: '10.0.0.1', port: 1884);
      final copy = original.copyWith(port: 2000);

      expect(copy.host, '10.0.0.1');
      expect(copy.port, 2000);
      // Untouched getters still apply defaults.
      expect(copy.allowAnonymous, true);
      expect(copy.credentials, isEmpty);
    });
  });

  group('merge', () {
    test('other fields win across a merge', () {
      final base = const MqttBrokerConfig(port: 1883);
      final other = const MqttBrokerConfig(port: 1884, host: '10.0.0.1');

      final merged = base.merge(other);

      expect(merged.port, 1884, reason: 'other field wins');
      expect(merged.host, '10.0.0.1');
    });

    test('merge(null) returns this', () {
      const config = MqttBrokerConfig(host: 'only');
      expect(identical(config.merge(null), config), isTrue);
    });

    test('null other fields leave this untouched', () {
      const base = MqttBrokerConfig(
        host: '1.2.3.4',
        port: 1234,
        allowAnonymous: false,
        credentials: {'alice': 'sha256:aaa'},
      );
      const overlay = MqttBrokerConfig(port: 9999);

      final merged = base.merge(overlay);

      expect(merged.host, '1.2.3.4');
      expect(merged.port, 9999);
      expect(merged.allowAnonymous, false);
      expect(merged.credentials, {'alice': 'sha256:aaa'});
    });

    test('credentials merge key-by-key with other winning', () {
      const base = MqttBrokerConfig(
        credentials: {'alice': 'sha256:aaa', 'bob': 'sha256:bbb'},
      );
      const other = MqttBrokerConfig(
        credentials: {'bob': 'sha256:overridden', 'carol': 'sha256:ccc'},
      );

      final merged = base.merge(other);

      expect(merged.credentials, {
        'alice': 'sha256:aaa',
        'bob': 'sha256:overridden',
        'carol': 'sha256:ccc',
      });
    });

    test('defaults < yaml < cli precedence chain', () {
      final defaults = const MqttBrokerConfig();
      final yaml = const MqttBrokerConfig(
        host: '192.168.1.1',
        port: 1884,
        allowAnonymous: false,
        credentials: {'yamlUser': 'sha256:yaml'},
      );
      final cli = const MqttBrokerConfig(
        port: 9000,
        credentials: {'cliUser': 'cli-secret'},
      );

      final config = defaults.merge(yaml).merge(cli);

      expect(config.host, '192.168.1.1');
      expect(config.port, 9000);
      expect(config.allowAnonymous, false);
      expect(config.credentials, {
        'yamlUser': 'sha256:yaml',
        'cliUser': 'cli-secret',
      });
    });
  });

  group('parseDuration', () {
    test('shorthand units', () {
      expect(parseDuration('500ms'), const Duration(milliseconds: 500));
      expect(parseDuration('90s'), const Duration(seconds: 90));
      expect(parseDuration('30m'), const Duration(minutes: 30));
      expect(parseDuration('1h'), const Duration(hours: 1));
      expect(parseDuration('2d'), const Duration(days: 2));
    });

    test('shorthand is case-insensitive', () {
      expect(parseDuration('1H'), const Duration(hours: 1));
      expect(parseDuration('30M'), const Duration(minutes: 30));
      expect(parseDuration('500MS'), const Duration(milliseconds: 500));
    });

    test('ISO-8601 durations', () {
      expect(parseDuration('PT1H'), const Duration(hours: 1));
      expect(parseDuration('PT1H30M'), const Duration(hours: 1, minutes: 30));
      expect(parseDuration('PT90S'), const Duration(seconds: 90));
    });

    test('bare integer means seconds', () {
      expect(parseDuration(3600), const Duration(hours: 1));
      expect(parseDuration('3600'), const Duration(hours: 1));
    });

    test('HH:MM and HH:MM:SS formats (both treated as hours:minutes[:seconds])', () {
      expect(parseDuration('01:30'), const Duration(hours: 1, minutes: 30));
      expect(parseDuration('01:30:00'), const Duration(hours: 1, minutes: 30));
    });

    test('Duration value passes through', () {
      expect(parseDuration(const Duration(days: 3)), const Duration(days: 3));
    });

    test('invalid values throw FormatException', () {
      expect(() => parseDuration('abc'), throwsA(isA<FormatException>()));
    });

    test('empty/null values return null', () {
      expect(parseDuration(''), isNull);
      expect(parseDuration(null), isNull);
    });
  });

  group('parseConfigFromMap', () {
    test('full valid config is parsed with all fields', () {
      final config = parseConfigFromMap({
        'host': '127.0.0.1',
        'port': 9000,
        'use_ssl': true,
        'ssl_cert_path': 'cert.pem',
        'ssl_key_path': 'key.pem',
        'allow_anonymous': false,
        'authentication_required': true,
        'session_expiry_interval': '2h',
        'message_expiry_interval': '10m',
        'retry_interval': '30s',
        'enable_persistence': true,
        'persistence_path': 'sessions.json',
        'credentials': [
          {'user': 'alice', 'sha256': 'deadbeef'},
        ],
      });

      expect(config.host, '127.0.0.1');
      expect(config.port, 9000);
      expect(config.useSSL, true);
      expect(config.sslCertPath, 'cert.pem');
      expect(config.sslKeyPath, 'key.pem');
      expect(config.allowAnonymous, false);
      expect(config.authenticationRequired, true);
      expect(config.sessionExpiryInterval, const Duration(hours: 2));
      expect(config.messageExpiryInterval, const Duration(minutes: 10));
      expect(config.retryInterval, const Duration(seconds: 30));
      expect(config.enablePersistence, true);
      expect(config.persistencePath, 'sessions.json');
      expect(config.credentials, {'alice': 'sha256:deadbeef'});
    });

    test('empty map yields defaults', () {
      final config = parseConfigFromMap({});

      expect(config.host, kDefaultConfig.host);
      expect(config.port, kDefaultConfig.port);
      expect(config.useSSL, kDefaultConfig.useSSL);
      expect(config.allowAnonymous, kDefaultConfig.allowAnonymous);
      expect(config.authenticationRequired, kDefaultConfig.authenticationRequired);
      expect(config.sessionExpiryInterval, kDefaultConfig.sessionExpiryInterval);
      expect(config.messageExpiryInterval, kDefaultConfig.messageExpiryInterval);
      expect(config.retryInterval, kDefaultConfig.retryInterval);
      expect(config.enablePersistence, kDefaultConfig.enablePersistence);
      expect(config.persistencePath, kDefaultConfig.persistencePath);
      expect(config.credentials, isEmpty);
    });

    test('invalid host throws FormatException', () {
      expect(
        () => parseConfigFromMap({'host': 'not a host!'}),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Invalid host value'),
          ),
        ),
      );
    });

    test('invalid port throws FormatException', () {
      expect(
        () => parseConfigFromMap({'port': 'not-a-number'}),
        throwsA(isA<FormatException>()),
      );
    });

    test('invalid bool throws FormatException', () {
      expect(
        () => parseConfigFromMap({'use_ssl': 'maybe'}),
        throwsA(isA<FormatException>()),
      );
    });

    test('invalid duration throws FormatException', () {
      expect(
        () => parseConfigFromMap({'session_expiry_interval': 'forever'}),
        throwsA(isA<FormatException>()),
      );
    });

    test('plaintext credential is hashed and warning is emitted', () {
      final warnings = <String>[];
      final config = parseConfigFromMap(
        {
          'credentials': [
            {'user': 'alice', 'pass': 's3cret'},
          ],
        },
        warn: warnings.add,
      );

      expect(config.credentials['alice'], hashPassword('s3cret'));
      expect(warnings, hasLength(1));
      expect(warnings.single, contains('WARNING'));
      expect(warnings.single, contains('alice'));
      expect(warnings.single, isNot(contains('s3cret')), reason: 'plaintext must never be logged');
    });

    test('sha256 credential is passed through', () {
      final config = parseConfigFromMap(
        {
          'credentials': [
            {'user': 'bob', 'sha256': 'abc123'},
          ],
        },
        warn: (_) {},
      );

      expect(config.credentials['bob'], 'sha256:abc123', reason: 'prefix is normalized in');
    });

    test('sha256 credential already carrying the prefix is kept as-is', () {
      final config = parseConfigFromMap(
        {
          'credentials': [
            {'user': 'bob', 'sha256': 'sha256:abc123'},
          ],
        },
        warn: (_) {},
      );

      expect(config.credentials['bob'], 'sha256:abc123');
    });

    test('both pass and sha256 keys is an error', () {
      expect(
        () => parseConfigFromMap(
          {
            'credentials': [
              {'user': 'x', 'pass': 'p', 'sha256': 'h'},
            ],
          },
          warn: (_) {},
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'Each credential entry must have exactly one of "pass" or "sha256"',
          ),
        ),
      );
    });

    test('neither pass nor sha256 key is an error', () {
      expect(
        () => parseConfigFromMap(
          {
            'credentials': [
              {'user': 'x'},
            ],
          },
          warn: (_) {},
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'Each credential entry must have exactly one of "pass" or "sha256"',
          ),
        ),
      );
    });

    test('non-list credentials is an error', () {
      expect(
        () => parseConfigFromMap({
          'credentials': {'user': 'alice', 'pass': 'x'},
        }),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'credentials must be a list of maps',
          ),
        ),
      );
    });

    test('non-map credential entry is an error', () {
      expect(
        () => parseConfigFromMap({
          'credentials': ['alice:secret'],
        }),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'Each credential entry must be a map',
          ),
        ),
      );
    });

    test('missing user key is an error', () {
      expect(
        () => parseConfigFromMap(
          {
            'credentials': [
              {'pass': 'secret'},
            ],
          },
          warn: (_) {},
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'Each credential entry must have a "user" key',
          ),
        ),
      );
    });

    test('empty password is an error', () {
      expect(
        () => parseConfigFromMap(
          {
            'credentials': [
              {'user': 'alice', 'pass': ''},
            ],
          },
          warn: (_) {},
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'Credential entry for user "alice" has an empty password',
          ),
        ),
      );
    });

    test('empty sha256 value is an error', () {
      expect(
        () => parseConfigFromMap(
          {
            'credentials': [
              {'user': 'alice', 'sha256': ''},
            ],
          },
          warn: (_) {},
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'Credential entry for user "alice" has an empty sha256 value',
          ),
        ),
      );
    });
  });

  group('loadYamlConfigFromString', () {
    test('parses a valid YAML document', () {
      final config = loadYamlConfigFromString('''
host: 192.168.0.5
port: 8883
use_ssl: false
allow_anonymous: false
session_expiry_interval: 2h
credentials:
  - user: admin
    sha256: "0000ffff"
''');

      expect(config.host, '192.168.0.5');
      expect(config.port, 8883);
      expect(config.useSSL, false);
      expect(config.allowAnonymous, false);
      expect(config.sessionExpiryInterval, const Duration(hours: 2));
      expect(config.credentials, {'admin': 'sha256:0000ffff'});
    });

    test('empty YAML yields defaults', () {
      final config = loadYamlConfigFromString('', warn: (_) {});

      expect(config.host, kDefaultConfig.host);
      expect(config.port, kDefaultConfig.port);
      expect(config.credentials, isEmpty);
    });

    test('YAML comments and null document are handled', () {
      final config = loadYamlConfigFromString('# only a comment\n', warn: (_) {});

      expect(config.port, kDefaultConfig.port);
    });

    test('non-map YAML root throws FormatException', () {
      expect(
        () => loadYamlConfigFromString('- just\n- a\n- list\n'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'Config root must be a YAML map',
          ),
        ),
      );
    });

    test('plaintext YAML credential is hashed via injected warn callback', () {
      final warnings = <String>[];
      final config = loadYamlConfigFromString('''
credentials:
  - user: bob
    pass: hunter2
''', warn: warnings.add);

      expect(config.credentials['bob'], hashPassword('hunter2'));
      expect(warnings.single, contains('WARNING'));
      expect(warnings.single, contains('bob'));
      expect(warnings.single, isNot(contains('hunter2')));
    });
  });

  group('loadYamlConfig', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('mqtt_config_test');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('missing file throws FileSystemException', () {
      final missing = '${tempDir.path}/does_not_exist.yaml';

      expect(
        () => loadYamlConfig(missing),
        throwsA(
          isA<FileSystemException>().having(
            (e) => e.message,
            'message',
            'Config file not found',
          ),
        ),
      );
    });

    test('valid file round-trips through load', () {
      final file = File('${tempDir.path}/server.yaml');
      file.writeAsStringSync('''
host: 127.0.0.1
port: 1884
allow_anonymous: false
credentials:
  - user: carol
    sha256: cafebabe
''');

      final config = loadYamlConfig(file.path);

      expect(config.host, '127.0.0.1');
      expect(config.port, 1884);
      expect(config.allowAnonymous, false);
      expect(config.credentials, {'carol': 'sha256:cafebabe'});
    });
  });
}
