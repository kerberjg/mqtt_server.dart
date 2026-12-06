import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:mqtt_server/mqtt_server.dart';
import 'package:typed_data/typed_data.dart' as typed;

/// Test Timing Debug Script
/// 
/// This script is designed to debug timing-related issues in message delivery,
/// particularly when multiple messages are published in rapid succession. It uses
/// similar timing patterns to actual test cases to reproduce issues that may not
/// appear in normal usage.
/// 
/// Use Case:
/// - Debugging message delivery timing issues
/// - Testing rapid-fire message publishing
/// - Reproducing test-specific timing scenarios
/// - Verifying message queue handling
/// 
/// Usage:
///   dart run bin/debug_test_timing.dart
/// 
/// Features:
/// - Uses exact timing patterns from test cases
/// - Creates two clients with similar naming to tests
/// - Subscribes before publishing
/// - Publishes 3 messages in rapid succession
/// - Collects messages with test-like timeout behavior
/// - Provides detailed timing information

void main() async {
  print('Testing with exact test timing...');

  // Find a free port
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = server.port;
  await server.close();

  // Start broker
  final config = MqttBrokerConfig(
    port: port,
    allowAnonymous: true,
    sessionExpiryInterval: const Duration(seconds: 30),
  );

  final broker = MqttBroker(config);
  await broker.start();
  await Future.delayed(const Duration(milliseconds: 50));

  // Create clients with similar naming to test
  final subscriber =
      MqttServerClient.withPort('localhost', 'test-client-123', port);
  final publisher =
      MqttServerClient.withPort('localhost', 'test-client-456', port);

  subscriber.logging(on: false);
  publisher.logging(on: false);

  final subConnect =
      MqttConnectMessage().withClientIdentifier('test-client-123').startClean();
  final pubConnect =
      MqttConnectMessage().withClientIdentifier('test-client-456').startClean();

  subscriber.connectionMessage = subConnect;
  publisher.connectionMessage = pubConnect;

  // Connect
  await subscriber.connect();
  await publisher.connect();

  await Future.delayed(const Duration(milliseconds: 50));

  // Subscribe
  subscriber.subscribe('sensor/#', MqttQos.atMostOnce);

  await Future.delayed(const Duration(milliseconds: 100));

  // Collect messages - exactly like the test does
  final messages = <MqttReceivedMessage<MqttMessage>>[];
  final completer = Completer<List<MqttReceivedMessage<MqttMessage>>>();

  final subscription = subscriber.updates?.listen(
    (List<MqttReceivedMessage<MqttMessage>> receivedMessages) {
      for (final msg in receivedMessages) {
        final publishMsg = msg.payload as MqttPublishMessage;
        final topic = msg.topic;
        final payload = utf8.decode(publishMsg.payload.message);
        print('RECEIVED: topic=$topic, payload=$payload');
        messages.add(msg);
      }
    },
    onError: (Object error) {
      if (!completer.isCompleted) {
        completer.complete(messages);
      }
    },
    onDone: () {
      if (!completer.isCompleted) {
        completer.complete(messages);
      }
    },
  );

  // Wait for messages with 3 second timeout like the test
  await Future.any([
    completer.future,
    Future.delayed(const Duration(seconds: 3), () {
      if (!completer.isCompleted) {
        completer.complete(messages);
      }
    }),
  ]);

  await subscription?.cancel();

  print('\n=== FINAL RESULTS ===');
  print('Total messages received: ${messages.length}');
  for (final msg in messages) {
    final publishMsg = msg.payload as MqttPublishMessage;
    final topic = msg.topic;
    final payload = utf8.decode(publishMsg.payload.message);
    print('  - $topic: $payload');
  }

  // Publish all 3 messages in rapid succession like the test does
  print('\nPublishing messages...');
  final data1 = typed.Uint8Buffer()..addAll(utf8.encode('zero-level-match'));
  publisher.publishMessage('sensor', MqttQos.atMostOnce, data1);

  final data2 = typed.Uint8Buffer()..addAll(utf8.encode('one-level-match'));
  publisher.publishMessage('sensor/temperature', MqttQos.atMostOnce, data2);

  final data3 = typed.Uint8Buffer()..addAll(utf8.encode('two-level-match'));
  publisher.publishMessage(
      'sensor/temperature/indoor', MqttQos.atMostOnce, data3);

  // Wait a bit more for messages to arrive
  await Future.delayed(const Duration(seconds: 2));

  print('\n=== AFTER WAIT ===');
  print('Total messages received: ${messages.length}');
  for (final msg in messages) {
    final publishMsg = msg.payload as MqttPublishMessage;
    final topic = msg.topic;
    final payload = utf8.decode(publishMsg.payload.message);
    print('  - $topic: $payload');
  }

  // Cleanup
  subscriber.disconnect();
  publisher.disconnect();
  await Future.delayed(const Duration(milliseconds: 100));
  await broker.stop();

  print('\nTest complete.');
}
