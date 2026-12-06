import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:mqtt_server/mqtt_server.dart';
import 'package:typed_data/typed_data.dart' as typed;

/// Wildcard Topic Matching Debug Script
/// 
/// This script is designed to debug and test wildcard topic matching in the MQTT broker.
/// It subscribes to topics using the '#' wildcard and publishes messages to various topic
/// levels to verify that wildcard matching works correctly.
/// 
/// Use Case:
/// - Debugging wildcard subscription issues
/// - Testing topic hierarchy matching
/// - Verifying multi-level wildcards (#) work as expected
/// 
/// Usage:
///   dart run bin/debug_wildcard.dart
/// 
/// Features:
/// - Starts an MQTT broker on a random port
/// - Creates subscriber and publisher clients
/// - Subscribes to 'sensor/#' wildcard
/// - Publishes to 'sensor', 'sensor/temperature', and 'sensor/temperature/indoor'
/// - Collects and displays all received messages
/// - Provides detailed broker state information

void main() async {
  print('Starting debug test for wildcard matching...');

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

  // Create clients
  final subscriber =
      MqttServerClient.withPort('localhost', 'test-subscriber', port);
  final publisher =
      MqttServerClient.withPort('localhost', 'test-publisher', port);

  subscriber.logging(on: false);
  publisher.logging(on: false);

  final subConnect =
      MqttConnectMessage().withClientIdentifier('test-subscriber').startClean();
  final pubConnect =
      MqttConnectMessage().withClientIdentifier('test-publisher').startClean();

  subscriber.connectionMessage = subConnect;
  publisher.connectionMessage = pubConnect;

  // Connect
  await subscriber.connect();
  await publisher.connect();

  await Future.delayed(const Duration(milliseconds: 50));

  // Subscribe
  subscriber.subscribe('sensor/#', MqttQos.atMostOnce);

  await Future.delayed(const Duration(milliseconds: 100));

  // Check what subscribers the broker knows about
  print('\n=== Broker State ===');
  final subscribers = broker.connectionsManager.getSubscribers('sensor');
  print('Subscribers for "sensor": $subscribers');

  final subscribers2 =
      broker.connectionsManager.getSubscribers('sensor/temperature');
  print('Subscribers for "sensor/temperature": $subscribers2');

  final subscribers3 =
      broker.connectionsManager.getSubscribers('sensor/temperature/indoor');
  print('Subscribers for "sensor/temperature/indoor": $subscribers3');

  // Test topic matching
  print('\n=== Topic Matching Tests ===');
  final testTopics = [
    'sensor',
    'sensor/temperature',
    'sensor/temperature/indoor'
  ];
  for (final topic in testTopics) {
    final subs = broker.connectionsManager.getSubscribers(topic);
    print('Topic: $topic -> Subscribers: $subs');
  }

  // Collect messages
  final messages = <MqttReceivedMessage<MqttMessage>>[];
  final completer = Completer<void>();

  final subscription = subscriber.updates?.listen(
    (List<MqttReceivedMessage<MqttMessage>> receivedMessages) {
      print('\n=== Received Message Batch ===');
      for (final msg in receivedMessages) {
        final publishMsg = msg.payload as MqttPublishMessage;
        final topic = msg.topic;
        final payload = utf8.decode(publishMsg.payload.message);
        print('Topic: $topic, Payload: $payload');
        messages.add(msg);
      }
    },
    onError: (error) {
      print('Error: $error');
      if (!completer.isCompleted) completer.complete();
    },
    onDone: () {
      if (!completer.isCompleted) completer.complete();
    },
  );

  // Publish messages
  print('\n=== Publishing Messages ===');
  final data1 = typed.Uint8Buffer()..addAll(utf8.encode('zero-level-match'));
  publisher.publishMessage('sensor', MqttQos.atMostOnce, data1);
  await Future.delayed(const Duration(milliseconds: 50));

  final data2 = typed.Uint8Buffer()..addAll(utf8.encode('one-level-match'));
  publisher.publishMessage('sensor/temperature', MqttQos.atMostOnce, data2);
  await Future.delayed(const Duration(milliseconds: 50));

  final data3 = typed.Uint8Buffer()..addAll(utf8.encode('two-level-match'));
  publisher.publishMessage(
      'sensor/temperature/indoor', MqttQos.atMostOnce, data3);

  // Wait for messages
  await Future.any([
    completer.future,
    Future.delayed(const Duration(seconds: 2), () {
      if (!completer.isCompleted) completer.complete();
    }),
  ]);

  print('\n=== Final Results ===');
  print('Total messages received: ${messages.length}');
  for (final msg in messages) {
    final publishMsg = msg.payload as MqttPublishMessage;
    final topic = msg.topic;
    final payload = utf8.decode(publishMsg.payload.message);
    print('  - $topic: $payload');
  }

  // Cleanup
  await subscription?.cancel();
  subscriber.disconnect();
  publisher.disconnect();
  await Future.delayed(const Duration(milliseconds: 100));
  await broker.stop();

  print('\nTest complete.');
}
