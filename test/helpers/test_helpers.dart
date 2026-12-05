import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:mqtt_server/mqtt_server.dart';
import 'package:test/test.dart';
import 'package:typed_data/typed_data.dart' as typed;

/// Finds a free port by binding to port 0, retrieving the assigned port,
/// and immediately closing the socket.
///
/// Returns the assigned port number. The port is not guaranteed to remain
/// free, but this is sufficient for test scenarios.
Future<int> findFreePort() async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = server.port;
  await server.close();
  return port;
}

/// Result returned by [startBroker], containing the broker instance
/// and the port it is listening on.
class BrokerHandle {
  final MqttBroker broker;
  final int port;

  BrokerHandle({required this.broker, required this.port});
}

/// Starts an [MqttBroker] on a random available port.
///
/// If [port] is provided, the broker will use that port instead.
/// [allowAnonymous] controls whether the broker accepts unauthenticated
/// connections (defaults to `true`).
///
/// Returns a [BrokerHandle] with the started broker and its port.
Future<BrokerHandle> startBroker({int? port, bool allowAnonymous = true}) async {
  final actualPort = port ?? await findFreePort();
  final config = MqttBrokerConfig(
    port: actualPort,
    allowAnonymous: allowAnonymous,
    sessionExpiryInterval: const Duration(seconds: 30),
  );

  final broker = MqttBroker(config);
  await broker.start();
  
  // Give the broker a moment to fully initialize
  await Future.delayed(const Duration(milliseconds: 50));

  return BrokerHandle(broker: broker, port: actualPort);
}

/// Stops the given [broker] and waits for it to shut down.
Future<void> stopBroker(MqttBroker broker) async {
  await broker.stop();
}

/// Creates a configured [MqttServerClient] connected to localhost on [port].
///
/// [clientId] defaults to a random identifier if not provided.
/// [cleanSession] controls whether the client requests a clean session.
/// [willTopic], [willMessage], and [willQos] configure the last will message.
/// [username] and [password] are optional credentials for authentication.
int _clientCounter = 0;

MqttServerClient createClient({
  required int port,
  String? clientId,
  bool cleanSession = true,
  String? willTopic,
  String? willMessage,
  MqttQos? willQos,
  bool? willRetain,
  String? username,
  String? password,
}) {
  _clientCounter++;
  final id = clientId ?? 'test-client-${DateTime.now().microsecondsSinceEpoch}-$_clientCounter';
  final client = MqttServerClient.withPort('localhost', id, port);

  client.logging(on: false);

  final connectMessage = MqttConnectMessage()
      .withClientIdentifier(id);

  if (cleanSession) {
    connectMessage.startClean();
  }

  if (willTopic != null) {
    connectMessage.withWillTopic(willTopic);
  }
  if (willMessage != null) {
    connectMessage.withWillMessage(willMessage);
  }
  if (willQos != null) {
    connectMessage.withWillQos(willQos);
  }
  if (willRetain != null && willRetain) {
    connectMessage.withWillRetain();
  }

  if (username != null && password != null) {
    connectMessage.authenticateAs(username, password);
  }

  client.connectionMessage = connectMessage;

  return client;
}

/// Creates an [MqttServerClient] with a custom connection message.
/// Useful for advanced testing scenarios like persistent sessions.
MqttServerClient createClientWithCustomConnect({
  required int port,
  required String clientId,
  required MqttConnectMessage connectMessage,
}) {
  final client = MqttServerClient.withPort('localhost', clientId, port);
  client.logging(on: false);
  client.connectionMessage = connectMessage;
  return client;
}

/// Connects the given [client] to the broker and asserts that the
/// connection was successful.
///
/// Throws an [AssertionError] if the connection fails or the client
/// does not reach the connected state.
Future<void> connectClient(MqttServerClient client) async {
  try {
    await client.connect();
  } catch (e) {
    fail('Failed to connect MQTT client: $e');
  }

  expect(
    client.connectionStatus?.state,
    MqttConnectionState.connected,
    reason: 'Client should be in connected state after connect',
  );
  
  // Give the connection a moment to fully stabilize
  await Future.delayed(const Duration(milliseconds: 50));
}

/// Subscribes to [topic] on [client], collects incoming messages for the
/// given [timeout], and returns them.
///
/// Messages are returned as a list of [MqttReceivedMessage<MqttMessage>].
/// If no messages arrive within [timeout], an empty list is returned.
Future<List<MqttReceivedMessage<MqttMessage>>> collectMessages(
  MqttServerClient client, {
  Duration timeout = const Duration(seconds: 2),
}) async {
  final messages = <MqttReceivedMessage<MqttMessage>>[];
  final completer = Completer<List<MqttReceivedMessage<MqttMessage>>>();

  final subscription = client.updates?.listen(
    (List<MqttReceivedMessage<MqttMessage>> receivedMessages) {
      messages.addAll(receivedMessages);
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

  await Future.any([
    completer.future,
    Future.delayed(timeout, () {
      if (!completer.isCompleted) {
        completer.complete(messages);
      }
    }),
  ]);

  await subscription?.cancel();

  return messages;
}

/// Publishes a message on [topic] with the given [qos] and [payload].
///
/// The [payload] string is encoded as UTF-8 bytes before publishing.
/// If [retained] is `true`, the message is published as retained.
void publishMessage(
  MqttServerClient client,
  String topic,
  MqttQos qos,
  String payload, {
  bool retained = false,
}) {
  final data = typed.Uint8Buffer()..addAll(utf8.encode(payload));
  client.publishMessage(topic, qos, data, retain: retained);
}

/// Disconnects the given [client] cleanly and waits for the disconnection
/// to complete.
Future<void> disconnectClient(MqttServerClient client) async {
  if (client.connectionStatus?.state == MqttConnectionState.connected) {
    client.disconnect();
    // Give the client a moment to complete the disconnect handshake
    await Future.delayed(const Duration(milliseconds: 100));
  }
}

/// Ensures the client is disconnected after test completion.
///
/// Useful in `tearDown` blocks:
/// ```dart
/// tearDown(() async {
///   await ensureDisconnected(client);
/// });
/// ```
Future<void> ensureDisconnected(MqttServerClient client) async {
  if (client.connectionStatus?.state == MqttConnectionState.connected) {
    await disconnectClient(client);
  }
}

/// Extracts the UTF-8 payload string from a received MQTT message.
String payloadToString(MqttReceivedMessage<MqttMessage> message) {
  final publishMessage = message.payload as MqttPublishMessage;
  return MqttPublishPayload.bytesToStringAsString(
    publishMessage.payload.message,
  );
}

/// Returns the first received message whose payload matches [expected].
MqttReceivedMessage<MqttMessage>? findMessageByPayload(
  List<MqttReceivedMessage<MqttMessage>> messages,
  String expected,
) {
  for (final message in messages) {
    if (payloadToString(message) == expected) {
      return message;
    }
  }
  return null;
}