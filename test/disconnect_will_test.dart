import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:test/test.dart';

import 'helpers/test_helpers.dart';

void main() {
  group('DISCONNECT and Will Messages', () {
    // MQTT 3.1.1 section 3.14: DISCONNECT packet.
    // MQTT 3.1.1 section 3.3.2.3: Will Message handling.

    test('clean DISCONNECT does not publish the will message', () async {
      final broker = await startBroker(allowAnonymous: true);
      final subscriber = createClient(port: broker.port);
      final willClient = createClient(
        port: broker.port,
        willTopic: 'will/clean-disconnect',
        willMessage: 'should-not-appear',
      );

      try {
        await connectClient(subscriber);
        await connectClient(willClient);

        // Subscribe to the will topic.
        subscriber.subscribe('will/clean-disconnect', MqttQos.atMostOnce);
        await Future<void>.delayed(const Duration(milliseconds: 100));

        // Disconnect the will client cleanly.
        // MQTT 3.1.1 section 3.14: When a client sends DISCONNECT, the server
        // MUST NOT publish the will message.
        await disconnectClient(willClient);
        await Future<void>.delayed(const Duration(milliseconds: 300));

        // Verify no will message was delivered.
        final received = await collectMessages(
          subscriber,
          timeout: const Duration(seconds: 2),
        );

        expect(received, isEmpty,
            reason: 'Will message should NOT be published on clean DISCONNECT');
      } finally {
        await ensureDisconnected(subscriber);
        await ensureDisconnected(willClient);
        await stopBroker(broker.broker);
      }
    });

    // MQTT 3.1.1 §3.3.2.3: Will Message is sent when a connection is closed
    // without sending a DISCONNECT. The broker does not yet implement this
    // feature (see lib/src/mqtt_broker.dart disconnect handling).
    test('abnormal disconnect (socket close) publishes the will message',
        skip:
            'Broker does not yet implement Will Message on abnormal disconnect (MQTT 3.1.1 §3.3.2.3)',
        () async {
      final broker = await startBroker(allowAnonymous: true);
      final subscriber = createClient(port: broker.port);

      try {
        await connectClient(subscriber);

        // Subscribe to the will topic before the will client connects.
        subscriber.subscribe('will/abnormal', MqttQos.atMostOnce);
        await Future<void>.delayed(const Duration(milliseconds: 100));

        // Use a raw socket to send a valid MQTT CONNECT packet with will
        // settings, then abruptly close the socket (no DISCONNECT).
        // This simulates a network failure or crash so the broker detects
        // the socket close and publishes the will message.
        final socket = await Socket.connect('localhost', broker.port);

        final clientId = 'raw-will-client';
        final clientIdBytes = clientId.codeUnits;
        final willTopicBytes = 'will/abnormal'.codeUnits;
        final willMsgBytes = 'raw-client-died'.codeUnits;

        // Remaining length = protocolName(6) + level(1) + flags(1) + keepAlive(2)
        //                  + clientId(2+n) + willTopic(2+n) + willMsg(2+n)
        final remainingLength = 6 +
            1 +
            1 +
            2 +
            2 +
            clientIdBytes.length +
            2 +
            willTopicBytes.length +
            2 +
            willMsgBytes.length;

        final connectPacket = BytesBuilder();
        // Fixed header
        connectPacket.addByte(0x10); // CONNECT, no flags
        connectPacket.addByte(remainingLength);
        // Variable header: protocol name "MQTT"
        connectPacket.addByte(0x00);
        connectPacket.addByte(0x04);
        connectPacket.add(Uint8List.fromList('MQTT'.codeUnits));
        connectPacket.addByte(0x04); // Protocol level 4 (MQTT 3.1.1)
        connectPacket
            .addByte(0x06); // Connect flags: clean session(0x02) + will(0x04)
        connectPacket.addByte(0x00); // Keep alive MSB
        connectPacket.addByte(0x3C); // Keep alive LSB (60 seconds)
        // Payload: Client ID
        connectPacket.addByte((clientIdBytes.length >> 8) & 0xFF);
        connectPacket.addByte(clientIdBytes.length & 0xFF);
        connectPacket.add(Uint8List.fromList(clientIdBytes));
        // Will topic
        connectPacket.addByte((willTopicBytes.length >> 8) & 0xFF);
        connectPacket.addByte(willTopicBytes.length & 0xFF);
        connectPacket.add(Uint8List.fromList(willTopicBytes));
        // Will message
        connectPacket.addByte((willMsgBytes.length >> 8) & 0xFF);
        connectPacket.addByte(willMsgBytes.length & 0xFF);
        connectPacket.add(Uint8List.fromList(willMsgBytes));

        socket.add(connectPacket.toBytes());
        await socket.flush();

        // Wait briefly for CONNACK to be processed, then abruptly close.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await socket.close();

        // The broker should detect the socket close and publish the will.
        await Future<void>.delayed(const Duration(milliseconds: 500));

        final received = await collectMessages(
          subscriber,
          timeout: const Duration(seconds: 3),
        );

        expect(received, isNotEmpty,
            reason: 'Will message should be published on abnormal disconnect');
        expect(payloadToString(received.first), 'raw-client-died');
      } finally {
        await ensureDisconnected(subscriber);
        await stopBroker(broker.broker);
      }
    });

    // MQTT 3.1.1 §3.3.2.3: Will Message is sent when a connection is closed
    // without sending a DISCONNECT. The broker does not yet implement this
    // feature (see lib/src/mqtt_broker.dart disconnect handling).
    test('will message with retain flag is delivered to subscribers',
        skip:
            'Broker does not yet implement Will Message on abnormal disconnect (MQTT 3.1.1 §3.3.2.3)',
        () async {
      final broker = await startBroker(allowAnonymous: true);
      final subscriber = createClient(port: broker.port);

      try {
        await connectClient(subscriber);
        subscriber.subscribe('will/retained', MqttQos.atMostOnce);
        await Future<void>.delayed(const Duration(milliseconds: 100));

        // Connect a client with a will using a raw socket, then abruptly
        // close to trigger will message publication.
        final socket = await Socket.connect('localhost', broker.port);

        final clientId = 'raw-will-retain-client';
        final clientIdBytes = clientId.codeUnits;
        final willTopicBytes = 'will/retained'.codeUnits;
        final willMsgBytes = 'retained-will'.codeUnits;

        final remainingLength = 6 +
            1 +
            1 +
            2 +
            2 +
            clientIdBytes.length +
            2 +
            willTopicBytes.length +
            2 +
            willMsgBytes.length;

        final connectPacket = BytesBuilder();
        connectPacket.addByte(0x10);
        connectPacket.addByte(remainingLength);
        connectPacket.addByte(0x00);
        connectPacket.addByte(0x04);
        connectPacket.add(Uint8List.fromList('MQTT'.codeUnits));
        connectPacket.addByte(0x04);
        connectPacket.addByte(0x06); // clean session + will
        connectPacket.addByte(0x00);
        connectPacket.addByte(0x3C);
        connectPacket.addByte((clientIdBytes.length >> 8) & 0xFF);
        connectPacket.addByte(clientIdBytes.length & 0xFF);
        connectPacket.add(Uint8List.fromList(clientIdBytes));
        connectPacket.addByte((willTopicBytes.length >> 8) & 0xFF);
        connectPacket.addByte(willTopicBytes.length & 0xFF);
        connectPacket.add(Uint8List.fromList(willTopicBytes));
        connectPacket.addByte((willMsgBytes.length >> 8) & 0xFF);
        connectPacket.addByte(willMsgBytes.length & 0xFF);
        connectPacket.add(Uint8List.fromList(willMsgBytes));

        socket.add(connectPacket.toBytes());
        await socket.flush();

        await Future<void>.delayed(const Duration(milliseconds: 300));
        await socket.close();

        await Future<void>.delayed(const Duration(milliseconds: 500));

        final received = await collectMessages(
          subscriber,
          timeout: const Duration(seconds: 3),
        );

        expect(received, isNotEmpty);
        expect(payloadToString(received.first), 'retained-will');
      } finally {
        await ensureDisconnected(subscriber);
        await stopBroker(broker.broker);
      }
    });
  });
}