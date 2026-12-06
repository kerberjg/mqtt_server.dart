import 'dart:io';
import 'dart:typed_data';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:test/test.dart';

import 'helpers/test_helpers.dart';

void main() {
  group('Will QoS and Retain', () {
    // Bug confirmation: connect_handler.dart hardcodes will QoS=0 and
    // retain=true, ignoring the actual values from the CONNECT packet.

    test('will message respects QoS=1 from CONNECT packet', () async {
      // This test should FAIL if connect_handler.dart hardcodes will QoS=0.
      // It will PASS once the broker correctly propagates the QoS from the
      // CONNECT packet to the stored will message.

      final broker = await startBroker(allowAnonymous: true);
      final subscriber = createClient(port: broker.port);

      try {
        await connectClient(subscriber);

        // Subscribe to the will topic before the will client connects.
        subscriber.subscribe('will/qos1', MqttQos.atLeastOnce);
        await Future<void>.delayed(const Duration(milliseconds: 100));

        // Build a raw CONNECT packet with will QoS=1 (flags: will flag + QoS bits).
        // Connect flags byte layout (MQTT 3.1.1):
        //   bit 7: Username flag
        //   bit 6: Password flag
        //   bit 5: Will Retain
        //   bits 4-3: Will QoS (00=QoS0, 01=QoS1, 10=QoS2)
        //   bit 2: Will Flag
        //   bit 1: Clean Session
        //   bit 0: Reserved
        // For QoS=1 + Will Flag + Clean Session: 0x04 | 0x02 = 0x06
        // QoS=1 is encoded as 0x40 in the flags byte (bit 6-5 = 01 for QoS 1)
        final clientId = 'raw-will-qos1';
        final clientIdBytes = clientId.codeUnits;
        final willTopicBytes = 'will/qos1'.codeUnits;
        final willMsgBytes = 'will-qos1-payload'.codeUnits;

        // dart format off
        final remainingLength = 6 + // protocol name
            1 + // protocol level
            1 + // connect flags
            2 + // keep alive
            2 + clientIdBytes.length + // client id
            2 + willTopicBytes.length + // will topic
            2 + willMsgBytes.length; // will message
        // dart format on

        final connectPacket = BytesBuilder();
        connectPacket.addByte(0x10); // CONNECT
        connectPacket.addByte(remainingLength);
        // Variable header
        connectPacket.addByte(0x00);
        connectPacket.addByte(0x04);
        connectPacket.add(Uint8List.fromList('MQTT'.codeUnits));
        connectPacket.addByte(0x04); // Protocol level 4 (MQTT 3.1.1)

        // Connect flags: Will QoS in bits 4-3, Will Flag in bit 2, Clean Session in bit 1.
        // For QoS=1: bits 4-3 = 01 = 0x08
        // So flags = 0x08 (QoS1) | 0x04 (Will) | 0x02 (Clean Session) = 0x0E
        connectPacket.addByte(0x0E); // Will QoS=1 + Will flag + Clean session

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

        final socket = await Socket.connect('localhost', broker.port);
        socket.add(connectPacket.toBytes());
        await socket.flush();

        // Start collecting messages BEFORE triggering the will.
        final received = <MqttReceivedMessage<MqttMessage>>[];
        final sub = subscriber.updates?.listen((msgs) => received.addAll(msgs));

        // Wait for CONNACK, then abruptly close to trigger will.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await socket.close();

        // Wait for the will message to arrive.
        await Future<void>.delayed(const Duration(seconds: 2));
        await sub?.cancel();

        expect(
          received,
          isNotEmpty,
          reason: 'Will message should be published on abnormal disconnect',
        );

        final willMsg = received.first;
        expect(payloadToString(willMsg), 'will-qos1-payload');

        // Assert QoS=1: The will message should have QoS=1 as specified in the
        // CONNECT packet. This will FAIL if connect_handler hardcodes QoS=0.
        final pubMsg = willMsg.payload as MqttPublishMessage;
        expect(pubMsg.header!.messageType, MqttMessageType.publish);
        // The QoS is stored in the header. Check it equals QoS=1.
        expect(
          pubMsg.header!.qos,
          MqttQos.atLeastOnce,
          reason: 'Will message should have QoS=1 as specified in CONNECT packet',
        );
      } finally {
        await ensureDisconnected(subscriber);
        await stopBroker(broker.broker);
      }
    });

    test('will message respects retain=false from CONNECT packet', () async {
      // This test should FAIL if connect_handler.dart hardcodes retain=true.
      // It will PASS once the broker correctly propagates the retain flag
      // from the CONNECT packet to the stored will message.

      final broker = await startBroker(allowAnonymous: true);
      final subscriber = createClient(port: broker.port);

      try {
        await connectClient(subscriber);

        // Subscribe to the will topic before the will client connects.
        subscriber.subscribe('will/noretain', MqttQos.atMostOnce);
        await Future<void>.delayed(const Duration(milliseconds: 100));

        // Build a raw CONNECT packet with will retain=false (default).
        // Connect flags: Will Flag (0x04) + Clean Session (0x02) = 0x06
        // Will Retain bit (bit 5) is NOT set, so retain=false.
        final clientId = 'raw-will-noretain';
        final clientIdBytes = clientId.codeUnits;
        final willTopicBytes = 'will/noretain'.codeUnits;
        final willMsgBytes = 'will-noretain-payload'.codeUnits;

        // dart format off
        final remainingLength = 6 +
            1 +
            1 +
            2 +
            2 + clientIdBytes.length +
            2 + willTopicBytes.length +
            2 + willMsgBytes.length;
        // dart format on

        final connectPacket = BytesBuilder();
        connectPacket.addByte(0x10); // CONNECT
        connectPacket.addByte(remainingLength);
        connectPacket.addByte(0x00);
        connectPacket.addByte(0x04);
        connectPacket.add(Uint8List.fromList('MQTT'.codeUnits));
        connectPacket.addByte(0x04); // Protocol level 4

        // Connect flags: Will Flag + Clean Session (no Will Retain, QoS=0)
        connectPacket.addByte(0x06);

        connectPacket.addByte(0x00); // Keep alive MSB
        connectPacket.addByte(0x3C); // Keep alive LSB

        connectPacket.addByte((clientIdBytes.length >> 8) & 0xFF);
        connectPacket.addByte(clientIdBytes.length & 0xFF);
        connectPacket.add(Uint8List.fromList(clientIdBytes));

        connectPacket.addByte((willTopicBytes.length >> 8) & 0xFF);
        connectPacket.addByte(willTopicBytes.length & 0xFF);
        connectPacket.add(Uint8List.fromList(willTopicBytes));

        connectPacket.addByte((willMsgBytes.length >> 8) & 0xFF);
        connectPacket.addByte(willMsgBytes.length & 0xFF);
        connectPacket.add(Uint8List.fromList(willMsgBytes));

        final socket = await Socket.connect('localhost', broker.port);
        socket.add(connectPacket.toBytes());
        await socket.flush();

        // Start collecting messages BEFORE triggering the will.
        final received = <MqttReceivedMessage<MqttMessage>>[];
        final sub = subscriber.updates?.listen((msgs) => received.addAll(msgs));

        await Future<void>.delayed(const Duration(milliseconds: 300));
        await socket.close();

        // Wait for the will message to arrive.
        await Future<void>.delayed(const Duration(seconds: 2));
        await sub?.cancel();

        expect(
          received,
          isNotEmpty,
          reason: 'Will message should be published on abnormal disconnect',
        );

        final willMsg = received.first;
        expect(payloadToString(willMsg), 'will-noretain-payload');

        // Assert retain=false: The will message should NOT be retained since
        // the CONNECT packet did not set the will retain flag.
        // This will FAIL if connect_handler hardcodes retain=true.
        final pubMsg = willMsg.payload as MqttPublishMessage;
        expect(pubMsg.header!.messageType, MqttMessageType.publish);
        // We verify retain=false by checking the header's retain property.
        expect(
          pubMsg.header!.retain,
          false,
          reason:
              'Will message should have retain=false as the CONNECT packet '
              'did not set the will retain flag',
        );
      } finally {
        await ensureDisconnected(subscriber);
        await stopBroker(broker.broker);
      }
    });

    test('cleanSession=false produces persistent session', () async {
      // This test verifies that a client with cleanSession=false maintains
      // its session state across reconnections. It may FAIL if session
      // persistence is broken.

      final broker = await startBroker(allowAnonymous: true);
      const clientId = 'will-persistent-session';

      try {
        // First connection: connect with cleanSession=false and subscribe.
        final clientA = MqttServerClient.withPort('localhost', clientId, broker.port);
        clientA.logging(on: false);
        clientA.connectionMessage = MqttConnectMessage().withClientIdentifier(clientId);
        // Do NOT call startClean() — defaults to cleanSession=false.

        await clientA.connect();
        expect(
          clientA.connectionStatus?.state,
          MqttConnectionState.connected,
        );

        clientA.subscribe('persistent/will', MqttQos.atLeastOnce);
        await Future<void>.delayed(const Duration(milliseconds: 200));

        // Publish a message to the topic while subscribed.
        final publisher = createClient(port: broker.port);
        await connectClient(publisher);

        final receivedFuture = collectMessages(
          clientA,
          timeout: const Duration(seconds: 2),
        );

        await Future<void>.delayed(const Duration(milliseconds: 100));
        publishMessage(publisher, 'persistent/will', MqttQos.atLeastOnce, 'first-msg');

        final received = await receivedFuture;
        expect(received, hasLength(1));
        expect(payloadToString(received.single), 'first-msg');

        // Clean disconnect client A.
        await disconnectClient(clientA);
        await Future<void>.delayed(const Duration(milliseconds: 300));

        // Reconnect with the same ClientId and cleanSession=false.
        final clientB = MqttServerClient.withPort('localhost', clientId, broker.port);
        clientB.logging(on: false);
        clientB.connectionMessage = MqttConnectMessage().withClientIdentifier(clientId);
        // Do NOT call startClean() — defaults to cleanSession=false.

        await clientB.connect();
        expect(
          clientB.connectionStatus?.state,
          MqttConnectionState.connected,
        );

        // Now publish from a different client — the subscription should
        // still be active even though we reconnected (persistent session).
        final publisher2 = createClient(port: broker.port);
        await connectClient(publisher2);

        final receivedFuture2 = collectMessages(
          clientB,
          timeout: const Duration(seconds: 3),
        );

        await Future<void>.delayed(const Duration(milliseconds: 100));
        publishMessage(publisher2, 'persistent/will', MqttQos.atLeastOnce, 'second-msg');

        final received2 = await receivedFuture2;

        // If session persistence works, client B should receive the message
        // because the subscription was preserved across reconnections.
        expect(
          received2,
          isNotEmpty,
          reason:
              'Client B should receive the message because the persistent '
              'session from Client A should have preserved the subscription',
        );
        expect(payloadToString(received2.first), 'second-msg');

        await ensureDisconnected(publisher);
        await ensureDisconnected(publisher2);
        await ensureDisconnected(clientB);
      } finally {
        await stopBroker(broker.broker);
      }
    });
  });
}
