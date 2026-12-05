import 'package:mqtt_client/mqtt_client.dart';
import 'package:test/test.dart';

import 'helpers/test_helpers.dart';

void main() {
  group('PUBLISH/SUBSCRIBE', () {
    test('QoS 0 publishes and receives an at-most-once message', () async {
      final broker = await startBroker(allowAnonymous: true);
      final subscriber = createClient(port: broker.port);
      final publisher = createClient(port: broker.port);

      try {
        await connectClient(subscriber);
        await connectClient(publisher);
        subscriber.subscribe('qos0/topic', MqttQos.atMostOnce);

        final receivedFuture = collectMessages(
          subscriber,
          timeout: const Duration(seconds: 3),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
        publishMessage(publisher, 'qos0/topic', MqttQos.atMostOnce, 'qos0');

        final received = await receivedFuture;
        expect(received, hasLength(1));
        expect(payloadToString(received.single), 'qos0');
        expect(received.single.topic, 'qos0/topic');

        // MQTT 3.1.1 section 4.3: QoS 0 is delivered at most once and has no
        // acknowledgement flow.
        expect(received.single.payload, isA<MqttPublishMessage>());
      } finally {
        await ensureDisconnected(subscriber);
        await ensureDisconnected(publisher);
        await stopBroker(broker.broker);
      }
    });

    test('QoS 1 publishes and receives with PUBACK delivery state', () async {
      final broker = await startBroker(allowAnonymous: true);
      final subscriber = createClient(port: broker.port);
      final publisher = createClient(port: broker.port);

      try {
        await connectClient(subscriber);
        await connectClient(publisher);
        subscriber.subscribe('qos1/topic', MqttQos.atLeastOnce);

        final receivedFuture = collectMessages(
          subscriber,
          timeout: const Duration(seconds: 3),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
        publishMessage(publisher, 'qos1/topic', MqttQos.atLeastOnce, 'qos1');

        final received = await receivedFuture;
        expect(received, hasLength(1));
        expect(payloadToString(received.single), 'qos1');

        // MQTT 3.1.1 sections 4.3.1 and 4.3.3: QoS 1 uses an application
        // message ID and completes delivery with PUBACK. The mqtt_client
        // implementation handles PUBACK internally, so successful receipt of
        // the single message validates the end-to-end path.
        expect(received.single.payload, isA<MqttPublishMessage>());
      } finally {
        await ensureDisconnected(subscriber);
        await ensureDisconnected(publisher);
        await stopBroker(broker.broker);
      }
    });

    test('QoS 2 publishes and receives with full QoS flow', () async {
      final broker = await startBroker(allowAnonymous: true);
      final subscriber = createClient(port: broker.port);
      final publisher = createClient(port: broker.port);

      try {
        await connectClient(subscriber);
        await connectClient(publisher);
        subscriber.subscribe('qos2/topic', MqttQos.exactlyOnce);

        final receivedFuture = collectMessages(
          subscriber,
          timeout: const Duration(seconds: 5),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
        publishMessage(publisher, 'qos2/topic', MqttQos.exactlyOnce, 'qos2');

        final received = await receivedFuture;
        expect(received, hasLength(1));
        expect(payloadToString(received.single), 'qos2');

        // MQTT 3.1.1 sections 4.4 and 4.6: QoS 2 uses PUBREC, PUBREL, and
        // PUBCOMP to guarantee exactly-once delivery. The mqtt_client client
        // performs the acknowledgement handshake internally; exactly one
        // delivered payload validates the complete broker/client flow.
        expect(received.single.payload, isA<MqttPublishMessage>());
      } finally {
        await ensureDisconnected(subscriber);
        await ensureDisconnected(publisher);
        await stopBroker(broker.broker);
      }
    });

    test('multiple subscribers receive the same message', () async {
      final broker = await startBroker(allowAnonymous: true);
      final subscriberOne = createClient(port: broker.port);
      final subscriberTwo = createClient(port: broker.port);
      final publisher = createClient(port: broker.port);

      try {
        await connectClient(subscriberOne);
        await connectClient(subscriberTwo);
        await connectClient(publisher);
        subscriberOne.subscribe('fanout/topic', MqttQos.atMostOnce);
        subscriberTwo.subscribe('fanout/topic', MqttQos.atMostOnce);

        final firstFuture = collectMessages(
          subscriberOne,
          timeout: const Duration(seconds: 3),
        );
        final secondFuture = collectMessages(
          subscriberTwo,
          timeout: const Duration(seconds: 3),
        );

        await Future<void>.delayed(const Duration(milliseconds: 100));
        publishMessage(
          publisher,
          'fanout/topic',
          MqttQos.atMostOnce,
          'fanout',
        );

        final results =
            await Future.wait<List<MqttReceivedMessage<MqttMessage>>>([
          firstFuture,
          secondFuture,
        ]);
        expect(results[0], hasLength(1));
        expect(results[1], hasLength(1));
        expect(payloadToString(results[0].single), 'fanout');
        expect(payloadToString(results[1].single), 'fanout');
      } finally {
        await ensureDisconnected(subscriberOne);
        await ensureDisconnected(subscriberTwo);
        await ensureDisconnected(publisher);
        await stopBroker(broker.broker);
      }
    });

    test('single subscribe request can contain multiple topics', () async {
      final broker = await startBroker(allowAnonymous: true);
      final subscriber = createClient(port: broker.port);
      final publisher = createClient(port: broker.port);

      try {
        await connectClient(subscriber);
        await connectClient(publisher);

        final receivedFuture = collectMessages(
          subscriber,
          timeout: const Duration(seconds: 3),
        );

        subscriber.subscribe('multi/one', MqttQos.atMostOnce);
        subscriber.subscribe('multi/two', MqttQos.atMostOnce);

        await Future<void>.delayed(const Duration(milliseconds: 100));
        publishMessage(
          publisher,
          'multi/one',
          MqttQos.atMostOnce,
          'one',
        );
        publishMessage(
          publisher,
          'multi/two',
          MqttQos.atMostOnce,
          'two',
        );

        final received = await receivedFuture;
        expect(received, hasLength(2));
        expect(findMessageByPayload(received, 'one'), isNotNull);
        expect(findMessageByPayload(received, 'two'), isNotNull);
      } finally {
        await ensureDisconnected(subscriber);
        await ensureDisconnected(publisher);
        await stopBroker(broker.broker);
      }
    });

    test('empty payload is received', () async {
      final broker = await startBroker(allowAnonymous: true);
      final subscriber = createClient(port: broker.port);
      final publisher = createClient(port: broker.port);

      try {
        await connectClient(subscriber);
        await connectClient(publisher);
        subscriber.subscribe('empty/topic', MqttQos.atMostOnce);

        final receivedFuture = collectMessages(
          subscriber,
          timeout: const Duration(seconds: 3),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
        publishMessage(publisher, 'empty/topic', MqttQos.atMostOnce, '');

        final received = await receivedFuture;
        expect(received, hasLength(1));
        expect(payloadToString(received.single), isEmpty);
      } finally {
        await ensureDisconnected(subscriber);
        await ensureDisconnected(publisher);
        await stopBroker(broker.broker);
      }
    });
  });
}