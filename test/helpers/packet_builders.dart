/// Shared MQTT packet builder helpers used across test suites.
library;

import 'dart:convert';
import 'dart:typed_data';

/// Builds a minimal MQTT 3.1.1 CONNECT packet for the given parameters.
Uint8List buildConnectPacket({
  required String clientId,
  bool cleanSession = true,
  bool willFlag = false,
  int willQos = 0,
  bool willRetain = false,
  String? willTopic,
  String? willMessage,
  bool usernameFlag = false,
  String? username,
  bool passwordFlag = false,
  String? password,
}) {
  var connectFlags = 0;
  if (cleanSession) connectFlags |= 0x02;
  if (willFlag) {
    connectFlags |= 0x04;
    connectFlags |= (willQos & 0x03) << 3;
    if (willRetain) connectFlags |= 0x20;
  }
  if (usernameFlag) connectFlags |= 0x80;
  if (passwordFlag) connectFlags |= 0x40;

  final builder = BytesBuilder(copy: false);

  // Variable header: protocol name + level + flags + keep alive.
  final protocolName = utf8.encode('MQTT');
  builder
    ..addByte(protocolName.length >> 8)
    ..addByte(protocolName.length & 0xFF)
    ..add(protocolName)
    ..addByte(4) // protocol level 4 (MQTT 3.1.1)
    ..addByte(connectFlags);

  builder
    ..addByte(60 >> 8)
    ..addByte(60 & 0xFF); // keep alive

  void addString(String value) {
    final bytes = utf8.encode(value);
    builder
      ..addByte(bytes.length >> 8)
      ..addByte(bytes.length & 0xFF)
      ..add(bytes);
  }

  addString(clientId);

  if (willFlag) {
    addString(willTopic!);
    final willBytes = utf8.encode(willMessage!);
    builder
      ..addByte(willBytes.length >> 8)
      ..addByte(willBytes.length & 0xFF)
      ..add(willBytes);
  }
  if (usernameFlag) {
    addString(username!);
  }
  if (passwordFlag) {
    addString(password!);
  }

  final variableHeader = builder.toBytes();

  return (BytesBuilder(copy: false)
        ..addByte(0x10) // CONNECT, packet type 1
        ..addByte(variableHeader.length)
        ..add(variableHeader))
      .toBytes();
}

/// Builds a minimal MQTT 3.1.1 SUBSCRIBE packet with the given topic filters.
Uint8List buildSubscribePacket(int messageId, List<({String topic, int qos})> filters) {
  final builder =
      BytesBuilder(copy: false)
        ..addByte((messageId >> 8) & 0xFF)
        ..addByte(messageId & 0xFF);

  for (final filter in filters) {
    final topicBytes = utf8.encode(filter.topic);
    builder
      ..addByte(topicBytes.length >> 8)
      ..addByte(topicBytes.length & 0xFF)
      ..add(topicBytes)
      ..addByte(filter.qos);
  }

  final variableHeader = builder.toBytes();
  return (BytesBuilder(copy: false)
        ..addByte(0x82) // SUBSCRIBE, packet type 8, required flags 0x02
        ..addByte(variableHeader.length)
        ..add(variableHeader))
      .toBytes();
}
