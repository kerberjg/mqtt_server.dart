import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:mqtt_client/mqtt_client.dart';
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
/// - Manually constructs MQTT CONNECT packet with will message
/// - Abruptly closes connection to trigger will message
/// - Verifies will message delivery to subscriber
/// - Uses MQTT protocol specification for packet construction
///
/// Note: This script manually constructs MQTT packets to precisely control
/// the connection behavior and will message configuration.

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

  final clientId = 'debug-will-client';
  final clientIdBytes = clientId.codeUnits;
  final willTopicBytes = 'will/debug'.codeUnits;
  final willMsgBytes = 'debug-will-message'.codeUnits;

  final remainingLength =
      6 +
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
  print('CONNECT sent, waiting for CONNACK...');

  await Future<void>.delayed(const Duration(milliseconds: 300));

  print('Closing socket abruptly...');
  await socket.close();

  await Future<void>.delayed(const Duration(milliseconds: 500));

  print('Checking for will message...');
  final received = await collectMessages(subscriber, timeout: const Duration(seconds: 2));

  print('Received ${received.length} messages');
  for (var msg in received) {
    print('  - ${msg.topic}');
  }

  await ensureDisconnected(subscriber);
  await stopBroker(broker.broker);

  print('Debug test complete');
}
