import 'package:mqtt_client/mqtt_client.dart';
import 'package:test/test.dart';

import 'helpers/test_helpers.dart';

void main() {
  group('Retained Messages', () {
    // MQTT 3.1.1 section 3.3.1.3: The RETAIN flag tells the server to
    // persist the message and deliver it to future subscribers.

    test('retained message is delivered to a new subscriber', () async {
      final broker = await startBroker(allowAnonymous: true);
      final publisher = createClient(port: broker.port);
      final subscriber = createClient(port: broker.port);

      try {
        await connectClient(publisher);
        await connectClient(subscriber);

        // Publish a retained message before the subscriber connects.
        publishMessage(
          publisher,
          'retained/topic',
          MqttQos.atMostOnce,
          'hello-retained',
          retained: true,
        );

        // Small delay to ensure the broker has stored the retained message.
        await Future<void>.delayed(const Duration(milliseconds: 200));

        // Subscribe AFTER the publish — should immediately receive the
        // retained message per MQTT 3.1.1 section 3.3.1.3.
        subscriber.subscribe('retained/topic', MqttQos.atMostOnce);

        final received = await collectMessages(
          subscriber,
          timeout: const Duration(seconds: 3),
        );

        expect(received, hasLength(1));
        expect(payloadToString(received.single), 'hello-retained');
        expect(received.single.topic, 'retained/topic');
      } finally {
        await ensureDisconnected(publisher);
        await ensureDisconnected(subscriber);
        await stopBroker(broker.broker);
      }
    });

    test('empty payload with retain flag clears the retained message', () async {
      final broker = await startBroker(allowAnonymous: true);
      final publisher = createClient(port: broker.port);
      final subscriber = createClient(port: broker.port);

      try {
        await connectClient(publisher);
        await connectClient(subscriber);

        // First, publish a retained message with a payload.
        publishMessage(publisher, 'retain/clear', MqttQos.atMostOnce, 'some-data', retained: true);
        await Future<void>.delayed(const Duration(milliseconds: 200));

        // Now publish an empty retained message to clear the retained state.
        // MQTT 3.1.1 section 3.3.1.3: A zero-length payload with RETAIN=1
        // means the server should remove the retained message.
        publishMessage(publisher, 'retain/clear', MqttQos.atMostOnce, '', retained: true);
        await Future<void>.delayed(const Duration(milliseconds: 200));

        // Subscribe — should NOT receive any message since it was cleared.
        subscriber.subscribe('retain/clear', MqttQos.atMostOnce);

        final received = await collectMessages(
          subscriber,
          timeout: const Duration(seconds: 2),
        );

        expect(received, isEmpty);
      } finally {
        await ensureDisconnected(publisher);
        await ensureDisconnected(subscriber);
        await stopBroker(broker.broker);
      }
    });

    test('only the last retained message per topic is kept', () async {
      final broker = await startBroker(allowAnonymous: true);
      final publisher = createClient(port: broker.port);
      final subscriber = createClient(port: broker.port);

      try {
        await connectClient(publisher);
        await connectClient(subscriber);

        // Publish two retained messages on the same topic.
        publishMessage(publisher, 'retain/last', MqttQos.atMostOnce, 'first', retained: true);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        publishMessage(publisher, 'retain/last', MqttQos.atMostOnce, 'second', retained: true);
        await Future<void>.delayed(const Duration(milliseconds: 200));

        // Subscribe — should only receive the most recent retained message.
        subscriber.subscribe('retain/last', MqttQos.atMostOnce);

        final received = await collectMessages(
          subscriber,
          timeout: const Duration(seconds: 3),
        );

        expect(received, hasLength(1));
        expect(payloadToString(received.single), 'second');
      } finally {
        await ensureDisconnected(publisher);
        await ensureDisconnected(subscriber);
        await stopBroker(broker.broker);
      }
    });

    test('retained message with QoS > 0 is delivered correctly', () async {
      final broker = await startBroker(allowAnonymous: true);
      final publisher = createClient(port: broker.port);
      final subscriber = createClient(port: broker.port);

      try {
        await connectClient(publisher);
        await connectClient(subscriber);

        // Publish a retained message with QoS 1.
        publishMessage(
          publisher,
          'retained/qos1',
          MqttQos.atLeastOnce,
          'qos1-retained',
          retained: true,
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));

        // Subscribe with QoS 1 — the effective QoS is min(publish QoS, sub QoS).
        subscriber.subscribe('retained/qos1', MqttQos.atLeastOnce);

        final received = await collectMessages(
          subscriber,
          timeout: const Duration(seconds: 3),
        );

        expect(received, hasLength(1));
        expect(payloadToString(received.single), 'qos1-retained');
        expect(received.single.payload, isA<MqttPublishMessage>());
      } finally {
        await ensureDisconnected(publisher);
        await ensureDisconnected(subscriber);
        await stopBroker(broker.broker);
      }
    });
  });
}
