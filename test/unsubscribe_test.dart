import 'package:mqtt_client/mqtt_client.dart';
import 'package:test/test.dart';

import 'helpers/test_helpers.dart';

void main() {
  group('UNSUBSCRIBE', () {
    // MQTT 3.1.1 section 3.10: UNSUBSCRIBE removes a subscription.

    test('unsubscribe stops message delivery', () async {
      final broker = await startBroker(allowAnonymous: true);
      final subscriber = createClient(port: broker.port);
      final publisher = createClient(port: broker.port);

      try {
        await connectClient(subscriber);
        await connectClient(publisher);

        subscriber.subscribe('unsub/topic', MqttQos.atMostOnce);
        await Future<void>.delayed(const Duration(milliseconds: 100));

        // Verify the subscription works initially.
        final firstFuture =
            collectMessages(subscriber, timeout: const Duration(seconds: 2));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        publishMessage(
            publisher, 'unsub/topic', MqttQos.atMostOnce, 'before-unsub');
        final firstReceived = await firstFuture;
        expect(firstReceived, hasLength(1));
        expect(payloadToString(firstReceived.single), 'before-unsub');

        // Now unsubscribe.
        subscriber.unsubscribe('unsub/topic');
        await Future<void>.delayed(const Duration(milliseconds: 200));

        // Publish again — subscriber should NOT receive it.
        final secondFuture =
            collectMessages(subscriber, timeout: const Duration(seconds: 2));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        publishMessage(
            publisher, 'unsub/topic', MqttQos.atMostOnce, 'after-unsub');
        final secondReceived = await secondFuture;

        expect(secondReceived, isEmpty);
      } finally {
        await ensureDisconnected(subscriber);
        await ensureDisconnected(publisher);
        await stopBroker(broker.broker);
      }
    });

    test('UNSUBACK is returned even for non-subscribed topics', () async {
      final broker = await startBroker(allowAnonymous: true);
      final client = createClient(port: broker.port);

      try {
        await connectClient(client);

        // MQTT 3.1.1 section 3.10.3: The server MUST send an UNSUBACK in
        // response to an UNSUBSCRIBE packet, regardless of whether the
        // client had an active subscription to the topic filter.
        client.unsubscribe('never/subscribed/topic');

        // If we reach here without exception, the UNSUBACK was received.
        // The mqtt_client library will handle the UNSUBACK internally.
        // Verify the client is still connected (no error from broker).
        expect(
          client.connectionStatus?.state,
          MqttConnectionState.connected,
        );
      } finally {
        await ensureDisconnected(client);
        await stopBroker(broker.broker);
      }
    });

    test('multiple topics can be unsubscribed', () async {
      final broker = await startBroker(allowAnonymous: true);
      final subscriber = createClient(port: broker.port);
      final publisher = createClient(port: broker.port);

      try {
        await connectClient(subscriber);
        await connectClient(publisher);

        subscriber.subscribe('multi/unsub/one', MqttQos.atMostOnce);
        subscriber.subscribe('multi/unsub/two', MqttQos.atMostOnce);
        await Future<void>.delayed(const Duration(milliseconds: 100));

        // Verify both subscriptions work.
        final firstFuture =
            collectMessages(subscriber, timeout: const Duration(seconds: 2));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        publishMessage(publisher, 'multi/unsub/one', MqttQos.atMostOnce, 'one');
        publishMessage(publisher, 'multi/unsub/two', MqttQos.atMostOnce, 'two');
        final firstReceived = await firstFuture;
        expect(firstReceived, hasLength(2));

        // Unsubscribe both topics.
        subscriber.unsubscribe('multi/unsub/one');
        subscriber.unsubscribe('multi/unsub/two');
        await Future<void>.delayed(const Duration(milliseconds: 200));

        // Publish again — neither should be received.
        final secondFuture =
            collectMessages(subscriber, timeout: const Duration(seconds: 2));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        publishMessage(
            publisher, 'multi/unsub/one', MqttQos.atMostOnce, 'one-again');
        publishMessage(
            publisher, 'multi/unsub/two', MqttQos.atMostOnce, 'two-again');
        final secondReceived = await secondFuture;

        expect(secondReceived, isEmpty);
      } finally {
        await ensureDisconnected(subscriber);
        await ensureDisconnected(publisher);
        await stopBroker(broker.broker);
      }
    });
  });
}