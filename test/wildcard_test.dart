import 'package:mqtt_client/mqtt_client.dart';
import 'package:test/test.dart';

import 'helpers/test_helpers.dart';

void main() {
  group('Wildcard Topic Matching', () {
    test('single-level wildcard matches exactly one topic level', () async {
      final broker = await startBroker(allowAnonymous: true);
      final subscriber = createClient(port: broker.port);
      final publisher = createClient(port: broker.port);

      try {
        await connectClient(subscriber);
        await connectClient(publisher);
        subscriber.subscribe('sport/+/runner', MqttQos.atMostOnce);

        final receivedFuture = collectMessages(
          subscriber,
          timeout: const Duration(seconds: 3),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
        publishMessage(
          publisher,
          'sport/tennis/runner',
          MqttQos.atMostOnce,
          'one-level-match',
        );
        publishMessage(
          publisher,
          'sport/tennis/player1/runner',
          MqttQos.atMostOnce,
          'too-many-levels',
        );

        final received = await receivedFuture;

        // MQTT 3.1.1 section 4.7.1.2: '+' matches exactly one topic level and
        // must not match a topic with additional levels.
        expect(received, hasLength(1));
        expect(payloadToString(received.single), 'one-level-match');
        expect(received.single.topic, 'sport/tennis/runner');
      } finally {
        await ensureDisconnected(subscriber);
        await ensureDisconnected(publisher);
        await stopBroker(broker.broker);
      }
    });

    test('multi-level wildcard matches zero or more remaining levels',
        () async {
      final broker = await startBroker(allowAnonymous: true);
      final subscriber = createClient(port: broker.port);
      final publisher = createClient(port: broker.port);

      try {
        await connectClient(subscriber);
        await connectClient(publisher);
        subscriber.subscribe('sensor/#', MqttQos.atMostOnce);

        final receivedFuture = collectMessages(
          subscriber,
          timeout: const Duration(seconds: 3),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
        publishMessage(
          publisher,
          'sensor',
          MqttQos.atMostOnce,
          'zero-level-match',
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        publishMessage(
          publisher,
          'sensor/temperature',
          MqttQos.atMostOnce,
          'one-level-match',
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        publishMessage(
          publisher,
          'sensor/temperature/indoor',
          MqttQos.atMostOnce,
          'two-level-match',
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final received = await receivedFuture;

        // MQTT 3.1.1 section 4.7.1.2: '#' matches the parent level and any
        // number of additional levels below it.
        expect(received, hasLength(3));
        expect(
          received.map((message) => message.topic),
          containsAll(<String>[
            'sensor',
            'sensor/temperature',
            'sensor/temperature/indoor',
          ]),
        );
        expect(
          received.map(payloadToString).toSet(),
          containsAll(<String>[
            'zero-level-match',
            'one-level-match',
            'two-level-match',
          ]),
        );
      } finally {
        await ensureDisconnected(subscriber);
        await ensureDisconnected(publisher);
        await stopBroker(broker.broker);
      }
    });

    test('multi-level wildcard alone matches every topic', () async {
      final broker = await startBroker(allowAnonymous: true);
      final subscriber = createClient(port: broker.port);
      final publisherOne = createClient(port: broker.port);
      final publisherTwo = createClient(port: broker.port);

      try {
        await connectClient(subscriber);
        await connectClient(publisherOne);
        await connectClient(publisherTwo);
        subscriber.subscribe('#', MqttQos.atMostOnce);

        final receivedFuture = collectMessages(
          subscriber,
          timeout: const Duration(seconds: 3),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
        publishMessage(
          publisherOne,
          'root',
          MqttQos.atMostOnce,
          'root-message',
        );
        publishMessage(
          publisherTwo,
          'home/living-room/temperature',
          MqttQos.atMostOnce,
          'nested-message',
        );

        final received = await receivedFuture;

        // MQTT 3.1.1 section 4.7.1.2: a subscription filter consisting only
        // of '#' matches all topics in the hierarchy.
        expect(received, hasLength(2));
        expect(
          received.map(payloadToString).toSet(),
          containsAll(<String>['root-message', 'nested-message']),
        );
      } finally {
        await ensureDisconnected(subscriber);
        await ensureDisconnected(publisherOne);
        await ensureDisconnected(publisherTwo);
        await stopBroker(broker.broker);
      }
    });

    test('non-matching topics do not receive wildcard messages', () async {
      final broker = await startBroker(allowAnonymous: true);
      final subscriber = createClient(port: broker.port);
      final publisher = createClient(port: broker.port);

      try {
        await connectClient(subscriber);
        await connectClient(publisher);
        subscriber.subscribe('alerts/+/email', MqttQos.atMostOnce);

        final receivedFuture = collectMessages(
          subscriber,
          timeout: const Duration(seconds: 2),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
        publishMessage(
          publisher,
          'alerts/sms/email',
          MqttQos.atMostOnce,
          'matching-message',
        );
        publishMessage(
          publisher,
          'alerts/sms',
          MqttQos.atMostOnce,
          'missing-final-level',
        );
        publishMessage(
          publisher,
          'alerts/sms/email/extra',
          MqttQos.atMostOnce,
          'extra-level',
        );

        final received = await receivedFuture;

        // MQTT 3.1.1 section 4.7.1.2: '+' must occupy exactly one level, so
        // shorter and longer topic hierarchies must not match.
        expect(received, hasLength(1));
        expect(received.single.topic, 'alerts/sms/email');
        expect(payloadToString(received.single), 'matching-message');
      } finally {
        await ensureDisconnected(subscriber);
        await ensureDisconnected(publisher);
        await stopBroker(broker.broker);
      }
    });
  });
}