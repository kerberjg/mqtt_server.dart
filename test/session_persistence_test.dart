import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:test/test.dart';

import 'helpers/test_helpers.dart';

void main() {
  group('Session Persistence (CleanSession=0)', () {
    // MQTT 3.1.1 section 3.1.2.4: Clean Session flag.

    test(
        'reconnect with same ClientId preserves subscriptions when cleanSession=false',
        () async {
      final broker = await startBroker(allowAnonymous: true);
      const clientId = 'persistent-session-client';

      // Create client manually to avoid the helper's startClean() issue.
      final firstConnection =
          MqttServerClient.withPort('localhost', clientId, broker.port);
      firstConnection.logging(on: false);
      // Do NOT call startClean() — defaults to cleanSession=false.
      firstConnection.connectionMessage =
          MqttConnectMessage().withClientIdentifier(clientId);

      try {
        // First connection: connect and subscribe.
        await firstConnection.connect();
        expect(
          firstConnection.connectionStatus?.state,
          MqttConnectionState.connected,
        );

        firstConnection.subscribe('persist/topic', MqttQos.atMostOnce);
        await Future<void>.delayed(const Duration(milliseconds: 200));

        // Clean disconnect.
        await disconnectClient(firstConnection);
        await Future<void>.delayed(const Duration(milliseconds: 300));

        // Reconnect with the same ClientId and cleanSession=false.
        final secondConnection =
            MqttServerClient.withPort('localhost', clientId, broker.port);
        secondConnection.logging(on: false);
        secondConnection.connectionMessage =
            MqttConnectMessage().withClientIdentifier(clientId);

        await secondConnection.connect();
        expect(
          secondConnection.connectionStatus?.state,
          MqttConnectionState.connected,
        );

        // Now publish from a different client — the subscription should
        // still be active even though we reconnected.
        final publisher = createClient(port: broker.port);
        await connectClient(publisher);

        final receivedFuture = collectMessages(
          secondConnection,
          timeout: const Duration(seconds: 3),
        );

        await Future<void>.delayed(const Duration(milliseconds: 100));
        publishMessage(publisher, 'persist/topic', MqttQos.atMostOnce,
            'persisted-message');

        final received = await receivedFuture;

        expect(received, hasLength(1));
        expect(payloadToString(received.single), 'persisted-message');

        await ensureDisconnected(publisher);
        await ensureDisconnected(secondConnection);
      } finally {
        await ensureDisconnected(firstConnection);
        await stopBroker(broker.broker);
      }
    });

    test('cleanSession=true discards session state on disconnect', () async {
      final broker = await startBroker(allowAnonymous: true);
      const clientId = 'clean-session-client';

      final firstConnection =
          MqttServerClient.withPort('localhost', clientId, broker.port);
      firstConnection.logging(on: false);
      firstConnection.connectionMessage =
          MqttConnectMessage().withClientIdentifier(clientId).startClean();

      try {
        // First connection: connect and subscribe.
        await firstConnection.connect();
        expect(
          firstConnection.connectionStatus?.state,
          MqttConnectionState.connected,
        );

        firstConnection.subscribe('clean/topic', MqttQos.atMostOnce);
        await Future<void>.delayed(const Duration(milliseconds: 200));

        // Clean disconnect with cleanSession=true should discard state.
        await disconnectClient(firstConnection);
        await Future<void>.delayed(const Duration(milliseconds: 300));

        // Reconnect with the same ClientId and cleanSession=true.
        final secondConnection = MqttServerClient.withPort('localhost', clientId, broker.port);
        secondConnection.logging(on: false);
        secondConnection.connectionMessage = MqttConnectMessage()
            .withClientIdentifier(clientId)
            .startClean();

        await secondConnection.connect();
        expect(
          secondConnection.connectionStatus?.state,
          MqttConnectionState.connected,
        );

        // Publish from another client — subscription should NOT be active.
        final publisher = createClient(port: broker.port);
        await connectClient(publisher);

        final receivedFuture = collectMessages(
          secondConnection,
          timeout: const Duration(seconds: 2),
        );

        await Future<void>.delayed(const Duration(milliseconds: 100));
        publishMessage(publisher, 'clean/topic', MqttQos.atMostOnce, 'should-not-receive');

        final received = await receivedFuture;

        expect(received, isEmpty, reason: 'Subscription should be discarded with cleanSession=true');

        await ensureDisconnected(publisher);
        await ensureDisconnected(secondConnection);
      } finally {
        await ensureDisconnected(firstConnection);
        await stopBroker(broker.broker);
      }
    });
  });
}