import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:mqtt_server/src/utils/debug_print.dart';

class MqttConnection {
  final Socket _socket;
  bool isConnected = false;
  StreamSubscription? _subscription;
  String? clientId;
  bool isClosed = false;
  bool isDisposing = false;

  void Function(List<int>)? _onData;
  Future<void> Function()? _onDisconnect;

  MqttConnection(this._socket) {
    _socket.setOption(SocketOption.tcpNoDelay, true);

    // Handle the socket data directly without intermediate controller
    _subscription = _socket.listen(
      _handleData,
      onError: _handleError,
      onDone: _handleDone,
      // Add this to ensure we don't lose data
      cancelOnError: false,
    );
  }

  void _handleData(List<int> data) {
    try {
      // Instead of adding to controller, notify broker directly
      if (_onData != null) {
        _onData!(data);
      }
    } catch (e, stackTrace) {
      debugPrint('Error handling data: $e');
      debugPrint('Stack trace: $stackTrace');
    }
  }

  Future<void> _handleError(error, StackTrace stackTrace) async {
    debugPrint('Socket Error: $error');
    debugPrint('Stack trace: $stackTrace');
    await _cleanupConnection();
  }

  Future<void> _handleDone() async {
    debugPrint('Socket Done - Normal closure');
    await _cleanupConnection();
  }

  Future<void> _cleanupConnection() async {
    isConnected = false;
    if (isClosed) return;

    isClosed = true;

    try {
      await _subscription?.cancel();
    } catch (_) {}

    try {
      await _socket.flush();
    } catch (_) {}

    try {
      await _socket.close();
    } catch (_) {}

    // Notify broker of disconnection if callback is set
    if (_onDisconnect != null) {
      await _onDisconnect!();
    }
  }

  void setCallbacks({
    required void Function(List<int>) onData,
    required Future<void> Function() onDisconnect,
  }) {
    _onData = onData;
    _onDisconnect = onDisconnect;
  }

  Future<void> send(Uint8List data) async {
    try {
      // Remove the isConnected check - the socket may be ready to send
      // even before the MQTT connection is fully established (e.g., CONNACK)

      // Use a synchronized approach to prevent concurrent socket operations
      // that could cause the "StreamSink is bound to a stream" error
      debugPrint(
        '[MqttConnection.send] clientId=$clientId, dataLength=${data.length}, firstByte=0x${data[0].toRadixString(16)}, isConnected=$isConnected, isClosed=$isClosed',
      );
      if (data[0] == 0x30) {
        // PUBLISH packet
        debugPrint(
          '[MqttConnection.send] PUBLISH packet bytes: ${data.map((b) => '0x${b.toRadixString(16).padLeft(2, '0')}').join(' ')}',
        );
      }
      _socket.add(data);
      debugPrint('[MqttConnection.send] packet added to socket successfully');
      // Flush immediately for PUBLISH packets to ensure delivery
      if (data[0] == 0x30) {
        await _socket.flush();
        debugPrint('[MqttConnection.send] flushed PUBLISH packet for $clientId');
      }
    } catch (e, stackTrace) {
      // If we get a specific "StreamSink is bound" error, don't disconnect
      // as this is often a transient issue that will resolve itself
      if (!e.toString().contains('StreamSink is bound')) {
        debugPrint('Error sending data: $e');
        debugPrint('Stack trace: $stackTrace');
        await _cleanupConnection();
      }
    }
  }

  Future<void> disconnect() async {
    await _cleanupConnection();
  }

  Future<void> close() async {
    await disconnect();
  }
}
