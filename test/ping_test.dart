import 'dart:async';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:test/test.dart';

import 'helpers/test_helpers.dart';

void main() {
  group('PINGREQ / PINGRESP', () {
    // MQTT 3.1.1 section 3.12: PINGREQ/PINGRESP keep-alive mechanism.

    test('PINGREQ receives PINGRESP', () async {
      final broker = await startBroker(allowAnonymous: true);

      final client = MqttServerClient.withPort(
          'localhost', 'ping-test-client', broker.port);
      client.logging(on: false);

      // Set a short keep-alive so PINGREQ fires quickly.
      client.keepAlivePeriod = 2;
      client.connectionMessage = MqttConnectMessage()
          .withClientIdentifier('ping-test-client')
          .startClean();

      final pongReceived = Completer<void>();
      client.pongCallback = () {
        if (!pongReceived.isCompleted) {
          pongReceived.complete();
        }
      };

      try {
        await client.connect();

        expect(
          client.connectionStatus?.state,
          MqttConnectionState.connected,
        );

        // Wait for the first PINGREQ/PINGRESP cycle.
        // MQTT 3.1.1 section 3.12.1: The client sends PINGREQ and expects
        // PINGRESP within the keep-alive interval.
        await pongReceived.future.timeout(
          const Duration(seconds: 5),
          onTimeout: () {
            fail('PINGRESP was not received within timeout');
          },
        );
      } finally {
        await ensureDisconnected(client);
        await stopBroker(broker.broker);
      }
    });

    test('multiple ping cycles are handled correctly', () async {
      final broker = await startBroker(allowAnonymous: true);

      final client = MqttServerClient.withPort(
          'localhost', 'ping-multi-client', broker.port);
      client.logging(on: false);

      client.keepAlivePeriod = 2;
      client.connectionMessage = MqttConnectMessage()
          .withClientIdentifier('ping-multi-client')
          .startClean();

      var pongCount = 0;
      final twoPongs = Completer<void>();
      client.pongCallback = () {
        pongCount++;
        if (pongCount >= 2 && !twoPongs.isCompleted) {
          twoPongs.complete();
        }
      };

      try {
        await client.connect();

        expect(
          client.connectionStatus?.state,
          MqttConnectionState.connected,
        );

        // Wait for at least two PINGREQ/PINGRESP cycles.
        await twoPongs.future.timeout(
          const Duration(seconds: 8),
          onTimeout: () {
            fail('Did not receive two PINGRESP responses within timeout');
          },
        );

        expect(pongCount, greaterThanOrEqualTo(2));

        // Verify client is still connected after multiple pings.
        expect(
          client.connectionStatus?.state,
          MqttConnectionState.connected,
        );
      } finally {
        await ensureDisconnected(client);
        await stopBroker(broker.broker);
      }
    });
  });
}