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

    // TODO(kerberjg): Replace fixed delay with an *ACK-awaiting async client (PUBACK/SUBACK).
    // NOTE: Delays here serialize the publisher and subscriber connections.
    test(
      'empty payload with retain flag clears the retained message',
      () async {
        final broker = await startBroker(allowAnonymous: true);
        final publisher = createClient(port: broker.port);
        final subscriber = createClient(port: broker.port);

        try {
          await connectClient(publisher);
          await connectClient(subscriber);

          // First, publish a retained message with a payload.
          publishMessage(
            publisher,
            'retain/clear',
            MqttQos.atMostOnce,
            'some-data',
            retained: true,
          );

          // Now publish an empty retained message to clear the retained state.
          // MQTT 3.1.1 section 3.3.1.3: A zero-length payload with RETAIN=1
          // means the server should remove the retained message.
          publishMessage(publisher, 'retain/clear', MqttQos.atMostOnce, '', retained: true);

          // The retained publish/clear pair travels on the publisher's TCP
          // connection while the SUBSCRIBE travels on a SEPARATE connection —
          // there is no cross-connection ordering guarantee. This delay lets
          // the broker process the publish/clear pair BEFORE the subscriber's
          // SUBSCRIBE is processed; otherwise a slow broker may process the
          // SUBSCRIBE first and deliver the retained message live.
          await Future<void>.delayed(const Duration(milliseconds: 200));

          subscriber.subscribe('retain/clear', MqttQos.atMostOnce);

          // Nothing may ever be delivered — the retained message was cleared
          // before any subscription existed.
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
      },
      tags: 'flaky',
      retry: 5,
    );

    // TODO(kerberjg): Replace fixed delay with an *ACK-awaiting async client (PUBACK/SUBACK).
    // NOTE: Delays here serialize the publisher and subscriber connections.
    test(
      'only the last retained message per topic is kept',
      () async {
        final broker = await startBroker(allowAnonymous: true);
        final publisher = createClient(port: broker.port);

        try {
          await connectClient(publisher);

          publishMessage(publisher, 'retain/last', MqttQos.atMostOnce, 'first', retained: true);
          publishMessage(publisher, 'retain/last', MqttQos.atMostOnce, 'second', retained: true);

          // The retained store is last-write-wins, but the broker processes
          // packets per TCP connection in FIFO order only — the publishes and
          // the late subscriber's SUBSCRIBE travel on SEPARATE connections with
          // no cross-connection ordering guarantee. This delay lets the broker
          // store the retained messages (last one wins) before any subscription
          // exists.
          await Future<void>.delayed(const Duration(milliseconds: 200));

          final lateSubscriber = createClient(port: broker.port);
          try {
            await connectClient(lateSubscriber);
            lateSubscriber.subscribe('retain/last', MqttQos.atMostOnce);

            final received = await collectMessages(
              lateSubscriber,
              timeout: const Duration(seconds: 3),
            );

            expect(received, hasLength(1));
            expect(payloadToString(received.single), 'second');
          } finally {
            await ensureDisconnected(lateSubscriber);
          }
        } finally {
          await ensureDisconnected(publisher);
          await stopBroker(broker.broker);
        }
      },
      tags: 'flaky',
      retry: 5,
    );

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
