import 'dart:async';
import 'dart:io';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:test/test.dart';

import 'helpers/packet_builders.dart';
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

        expect(
          received,
          isEmpty,
          reason: 'Will message should NOT be published on clean DISCONNECT',
        );
      } finally {
        await ensureDisconnected(subscriber);
        await ensureDisconnected(willClient);
        await stopBroker(broker.broker);
      }
    });

    // MQTT 3.1.1 §3.3.2.3: Will Message is sent when a connection is closed
    // without sending a DISCONNECT.
    test('abnormal disconnect (socket close) publishes the will message', () async {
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

        final connectPacket = buildConnectPacket(
          clientId: 'raw-will-client',
          willFlag: true,
          willTopic: 'will/abnormal',
          willMessage: 'raw-client-died',
        );

        socket.add(connectPacket);
        await socket.flush();

        // Start collecting messages BEFORE triggering the will.
        final received = <MqttReceivedMessage<MqttMessage>>[];
        final sub = subscriber.updates?.listen((msgs) => received.addAll(msgs));

        // Wait briefly for CONNACK to be processed, then abruptly close.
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
        expect(payloadToString(received.first), 'raw-client-died');
      } finally {
        await ensureDisconnected(subscriber);
        await stopBroker(broker.broker);
      }
    });

    // MQTT 3.1.1 §3.3.2.3: Will Message is sent when a connection is closed
    // without sending a DISCONNECT.
    test('will message with retain flag is delivered to subscribers', () async {
      final broker = await startBroker(allowAnonymous: true);
      final subscriber = createClient(port: broker.port);

      try {
        await connectClient(subscriber);
        subscriber.subscribe('will/retained', MqttQos.atMostOnce);
        await Future<void>.delayed(const Duration(milliseconds: 100));

        // Connect a client with a will using a raw socket, then abruptly
        // close to trigger will message publication.
        final socket = await Socket.connect('localhost', broker.port);

        final connectPacket = buildConnectPacket(
          clientId: 'raw-will-retain-client',
          willFlag: true,
          willTopic: 'will/retained',
          willMessage: 'retained-will',
        );

        socket.add(connectPacket);
        await socket.flush();

        // Start collecting messages BEFORE triggering the will.
        final received = <MqttReceivedMessage<MqttMessage>>[];
        final sub = subscriber.updates?.listen((msgs) => received.addAll(msgs));

        await Future<void>.delayed(const Duration(milliseconds: 300));
        await socket.close();

        await Future<void>.delayed(const Duration(seconds: 2));
        await sub?.cancel();

        expect(received, isNotEmpty);
        expect(payloadToString(received.first), 'retained-will');
      } finally {
        await ensureDisconnected(subscriber);
        await stopBroker(broker.broker);
      }
    });
  });
}
