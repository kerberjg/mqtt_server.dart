import 'dart:async';
import 'dart:io';
import 'package:mqtt_client/mqtt_client.dart';
import '../helpers/packet_builders.dart';
import '../helpers/test_helpers.dart';

/// Last Will and Testament (LWT) Debug Script
///
/// This script is designed to debug Last Will and Testament (LWT) functionality
/// in the MQTT broker. It creates a raw socket connection, sends a CONNECT packet
/// with a will message configured, then abruptly closes the connection to verify
/// that the broker properly publishes the will message.
///
/// Use Case:
/// - Debugging LWT message delivery
/// - Testing will message configuration
/// - Verifying will message publication on abnormal disconnect
/// - Testing raw protocol implementation
///
/// Usage:
///   dart run bin/debug_will.dart
///
/// Features:
/// - Creates a subscriber to receive will messages
/// - Establishes raw socket connection
/// - Builds the MQTT CONNECT packet with will message
/// - Abruptly closes connection to trigger will message
/// - Verifies will message delivery to subscriber
///
/// Note: The CONNECT packet is built to precisely control the
/// connection behavior and will message configuration.

void main() async {
  print('Starting debug test...');

  final broker = await startBroker(allowAnonymous: true);
  final subscriber = createClient(port: broker.port);

  await subscriber.connect();
  print('Subscriber connected: ${subscriber.connectionStatus?.state}');
  subscriber.subscribe('will/debug', MqttQos.atMostOnce);
  await Future<void>.delayed(const Duration(milliseconds: 200));

  print('Subscriber connected and subscribed');

  // Create raw socket client
  final socket = await Socket.connect('localhost', broker.port);
  print('Raw socket connected');

  final connectPacket = buildConnectPacket(
    clientId: 'debug-will-client',
    willFlag: true,
    willTopic: 'will/debug',
    willMessage: 'debug-will-message',
  );

  socket.add(connectPacket);
  await socket.flush();
  print('CONNECT sent, waiting for CONNACK...');

  await Future<void>.delayed(const Duration(milliseconds: 300));

  // Attach the message collector BEFORE closing the socket: `updates` is a
  // broadcast stream, so the will PUBLISH flushed ~10ms after the socket
  // close would otherwise be dropped and the script would report 0 messages.
  final received = <MqttReceivedMessage<MqttMessage>>[];
  final subscription = subscriber.updates?.listen(
    (msgs) => received.addAll(msgs),
  );

  print('Closing client socket...');
  socket.destroy();

  print('Checking for will message...');

  // Wait for the will message to arrive, up to 2 seconds.
  await Future<void>.delayed(const Duration(seconds: 2));
  await subscription?.cancel();

  print('Received ${received.length} messages');
  for (var msg in received) {
    print('  - ${msg.topic}');
  }

  if (received.isEmpty) {
    exit(1);
  }

  await ensureDisconnected(subscriber);
  await stopBroker(broker.broker);

  print('Debug test complete');
}
