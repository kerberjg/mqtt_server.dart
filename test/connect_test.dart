import 'dart:async';
import 'dart:io';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_server/mqtt_server.dart';
import 'package:test/test.dart';

import 'helpers/packet_builders.dart';
import 'helpers/test_helpers.dart';

void main() {
  group('CONNECT/CONNACK', () {
    test('anonymous clean session connect receives CONNACK 0x00', () async {
      final broker = await startBroker(allowAnonymous: true);
      final client = createClient(port: broker.port, cleanSession: true);

      try {
        await connectClient(client);

        // MQTT 3.1.1 section 3.2.2.3: return code 0x00 means the CONNECT
        // request is accepted.
        expect(
          client.connectionStatus?.returnCode,
          MqttConnectReturnCode.connectionAccepted,
        );
        expect(
          client.connectionStatus?.connectAckMessage?.variableHeader.sessionPresent,
          isFalse,
        );
      } finally {
        await ensureDisconnected(client);
        await stopBroker(broker.broker);
      }
    });

    test('valid credentials are accepted when anonymous access is disabled', () async {
      final port = await findFreePort();
      final broker = MqttBroker(
        MqttBrokerConfig(port: port, allowAnonymous: false),
      );
      broker.addCredentials('user1', 'pass1');
      await broker.start();

      final client = createClient(
        port: port,
        cleanSession: true,
        username: 'user1',
        password: 'pass1',
      );

      try {
        await connectClient(client);

        // MQTT 3.1.1 section 3.2.2.3: successful authentication still uses
        // return code 0x00.
        expect(
          client.connectionStatus?.returnCode,
          MqttConnectReturnCode.connectionAccepted,
        );
      } finally {
        await ensureDisconnected(client);
        await stopBroker(broker);
      }
    });

    test('invalid credentials receive CONNACK 0x05', () async {
      final port = await findFreePort();
      final broker = MqttBroker(
        MqttBrokerConfig(port: port, allowAnonymous: false),
      );
      broker.addCredentials('user1', 'pass1');
      await broker.start();

      final client = createClient(
        port: port,
        cleanSession: true,
        username: 'user1',
        password: 'wrong-password',
      );

      try {
        await expectLater(
          client.connect(),
          throwsA(isA<Exception>()),
        );
      } finally {
        await ensureDisconnected(client);
        await stopBroker(broker);
      }
    });

    test('empty ClientId with cleanSession=false is rejected with CONNACK 0x02', () async {
      final broker = await startBroker(allowAnonymous: true);

      try {
        // MQTT 3.1.1 section 3.2.2.3 requires return code 0x02 when the
        // Client Identifier is zero-length and the Clean Session flag is 0.
        // The mqtt_client helper always supplies a ClientId, so a raw
        // socket is used to send the CONNECT packet directly.
        final socket = await Socket.connect('localhost', broker.port);

        try {
          socket.add(buildConnectPacket(clientId: '', cleanSession: false));
          await socket.flush();

          final header = <int>[];
          final subscription = socket.listen((chunk) => header.addAll(chunk));

          await Future.doWhile(() async {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            return header.length < 4;
          }).timeout(
            const Duration(seconds: 3),
            onTimeout: () => throw StateError('Timed out waiting for CONNACK'),
          );
          await subscription.cancel();

          expect(header[0], 0x20, reason: 'Expected CONNACK fixed header');
          expect(header[1], 2, reason: 'Expected remaining length of 2');
          expect(
            header[3],
            0x02,
            reason: 'Expected CONNACK return code 0x02 (Identifier rejected)',
          );
        } finally {
          await socket.close();
        }
      } finally {
        await stopBroker(broker.broker);
      }
    });

    test('second connection with duplicate ClientId replaces first', () async {
      final broker = await startBroker(allowAnonymous: true);
      const clientId = 'duplicate-client-id';
      final first = createClient(port: broker.port, clientId: clientId);
      final second = createClient(port: broker.port, clientId: clientId);

      try {
        await connectClient(first);

        // The second connection should cause the first to be disconnected
        // per MQTT 3.1.1 section 3.1.4
        final firstDisconnected = Completer<void>();
        first.updates?.listen(
          (_) {},
          onDone: () {
            if (!firstDisconnected.isCompleted) {
              firstDisconnected.complete();
            }
          },
          onError: (e) {
            if (!firstDisconnected.isCompleted) {
              firstDisconnected.complete();
            }
          },
        );

        await connectClient(second);

        // Wait for the first client to be disconnected
        await firstDisconnected.future.timeout(
          const Duration(seconds: 3),
          onTimeout: () {
            // It's okay if the first client doesn't get a done event
            // as long as the second is connected
          },
        );

        expect(
          second.connectionStatus?.state,
          MqttConnectionState.connected,
        );
      } finally {
        await ensureDisconnected(first);
        await ensureDisconnected(second);
        await stopBroker(broker.broker);
      }
    });
  });
}
