import 'dart:convert';
import 'dart:typed_data';

import 'package:mqtt_server/src/core/mqtt_packet_parser.dart';
import 'package:mqtt_server/src/core/packet_generator.dart';
import 'package:test/test.dart';

import 'helpers/packet_builders.dart';

void main() {
  group('MqttPacketParser', () {
    test('getPacketType extracts the high nibble', () {
      expect(MqttPacketParser.getPacketType(Uint8List.fromList([0x10, 0x00])), 1); // CONNECT
      expect(MqttPacketParser.getPacketType(Uint8List.fromList([0x30, 0x00])), 3); // PUBLISH
      expect(MqttPacketParser.getPacketType(Uint8List.fromList([0xD0, 0x00])), 13); // PINGREQ
      expect(MqttPacketParser.getPacketType(Uint8List(0)), 0);
    });

    test('parseConnectPacket extracts all fields', () {
      final packet = buildConnectPacket(
        clientId: 'test-client',
        cleanSession: false,
        willFlag: true,
        willTopic: 'will/topic',
        willMessage: 'bye',
        usernameFlag: true,
        username: 'alice',
        passwordFlag: true,
        password: 'secret',
      );

      final result = MqttPacketParser.parseConnectPacket(packet);

      expect(result.protocol, 'MQTT');
      expect(result.version, 4);
      expect(result.cleanSession, false);
      expect(result.willFlag, true);
      expect(result.usernameFlag, true);
      expect(result.passwordFlag, true);
      expect(result.keepAlive, 60);
      expect(result.clientId, 'test-client');
      expect(result.willTopic, 'will/topic');
      expect(result.willMessage, utf8.encode('bye'));
      expect(result.username, 'alice');
      expect(result.password, 'secret');
    });

    test('parseConnectPacket handles minimal clean session', () {
      final packet = buildConnectPacket(clientId: 'minimal', cleanSession: true);

      final result = MqttPacketParser.parseConnectPacket(packet);

      expect(result.clientId, 'minimal');
      expect(result.cleanSession, true);
      expect(result.willFlag, false);
      expect(result.usernameFlag, false);
      expect(result.passwordFlag, false);
      expect(result.willTopic, isNull);
      expect(result.username, isNull);
      expect(result.password, isNull);
    });

    test('parseSubscribePacket extracts filters', () {
      final packet = buildSubscribePacket(42, [
        (topic: 'a/b', qos: 0),
        (topic: 'c/#', qos: 1),
      ]);

      final result = MqttPacketParser.parseSubscribePacket(packet);

      expect(result.messageId, 42);
      expect(result.subscriptions, [
        (topic: 'a/b', qos: 0),
        (topic: 'c/#', qos: 1),
      ]);
    });

    test('parseConnackPacket extracts return code', () {
      final packet = PacketGenerator.connectackPacket(0);

      final result = MqttPacketParser.parseConnackPacket(packet);

      expect(result.returnCode, 0);
      expect(result.sessionPresent, false);
    });

    test('parseMessageIdPacket extracts the id', () {
      final packet = PacketGenerator.pubackPacket(258);

      expect(MqttPacketParser.parseMessageIdPacket(packet), 258);
    });

    test('parseSubackPacket extracts granted QoS levels', () {
      final packet = PacketGenerator.subackPacket(7, [0, 1]);

      final result = MqttPacketParser.parseSubackPacket(packet);

      expect(result.messageId, 7);
      expect(result.grantedQos, [0, 1]);
    });
  });

  group('PacketGenerator / MqttPacketParser round-trips', () {
    test('publishPacket (QoS 0) parses back', () {
      final packet = PacketGenerator.publishPacket(
        topic: 'test/topic',
        payload: Uint8List.fromList(utf8.encode('hello')),
        qos: 0,
        messageId: 0,
        retain: false,
        isDuplicate: false,
      );

      final result = MqttPacketParser.parsePublishPacket(packet);

      expect(result.topic, 'test/topic');
      expect(result.payload, utf8.encode('hello'));
      expect(result.qos, 0);
      expect(result.messageId, isNull);
      expect(result.retain, false);
      expect(result.duplicate, false);
    });

    test('publishPacket (QoS 1, retain) parses back', () {
      final packet = PacketGenerator.publishPacket(
        topic: 'qos1/topic',
        payload: Uint8List.fromList(utf8.encode('payload')),
        qos: 1,
        messageId: 42,
        retain: true,
        isDuplicate: false,
      );

      final result = MqttPacketParser.parsePublishPacket(packet);

      expect(result.topic, 'qos1/topic');
      expect(result.payload, utf8.encode('payload'));
      expect(result.qos, 1);
      expect(result.messageId, 42);
      expect(result.retain, true);
      expect(result.duplicate, false);
    });

    test('publishPacket (QoS 2, duplicate) parses back', () {
      final packet = PacketGenerator.publishPacket(
        topic: 'dup/topic',
        payload: Uint8List.fromList([1, 2, 3]),
        qos: 2,
        messageId: 7,
        retain: false,
        isDuplicate: true,
      );

      final result = MqttPacketParser.parsePublishPacket(packet);

      expect(result.topic, 'dup/topic');
      expect(result.payload, [1, 2, 3]);
      expect(result.qos, 2);
      expect(result.messageId, 7);
      expect(result.duplicate, true);
      expect(result.retain, false);
    });

    test('connectack / pingresp / puback / pubrec / pubrel / pubcomp / unsuback types', () {
      expect(PacketGenerator.connectackPacket(0)[0], 0x20);
      expect(PacketGenerator.pingrespPacket(), Uint8List.fromList([0xD0, 0x00]));
      expect(PacketGenerator.pubackPacket(1)[0], 0x40);
      expect(PacketGenerator.pubrecPacket(1)[0], 0x50);
      expect(PacketGenerator.pubrelPacket(1)[0], 0x62);
      expect(PacketGenerator.pubcompPacket(1)[0], 0x70);
      expect(PacketGenerator.unsubackPacket(1)[0], 0xB0);
    });

    test('pingresp round-trips through getPacketType', () {
      final packet = PacketGenerator.pingrespPacket();

      expect(MqttPacketParser.getPacketType(packet), 13); // PINGRESP
    });
  });
}
