import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mqtt_server/src/utils/debug_print.dart';
import 'package:path/path.dart' as path;

import 'package:mqtt_server/mqtt_server.dart';
import 'package:mqtt_server/src/core/connections_manager.dart';
import 'package:mqtt_server/src/core/packet_handler_registry.dart';
import 'package:mqtt_server/src/models/mqtt_connection.dart';
import 'package:mqtt_server/src/models/mqtt_credentials.dart';
import 'package:mqtt_server/src/models/mqtt_session.dart';

class MqttBroker {
  late MqttBrokerConfig config;
  late MessageManager messageManager;
  late ConnectionsManager connectionsManager;
  late PacketHandlerRegistry _packetHandlerRegistry;
  final Map<String, MqttCredentials> _credentials = {};

  ServerSocket? _server;
  SecureServerSocket? _secureServer;
  bool _isRunning = false;

  MqttBroker([MqttBrokerConfig? brokerConfig]) {
    config = brokerConfig ?? MqttBrokerConfig();
    messageManager = MessageManager(this);
    connectionsManager = ConnectionsManager(this);
    _packetHandlerRegistry = PacketHandlerRegistry(this);
  }

  /*
   *  Broker Lifecycle
   */

  Future<void> start() async {
    if (_isRunning) {
      throw StateError('Broker is already running');
    }

    try {
      final bindAddress = InternetAddress.tryParse(config.host);
      if (bindAddress == null) {
        throw ArgumentError('Invalid host address: ${config.host}');
      }

      if (config.useSSL) {
        if (config.sslCertPath == null || config.sslKeyPath == null) {
          throw ArgumentError('Certificate and private key paths are required for SSL');
        }

        SecurityContext context =
            SecurityContext()
              ..useCertificateChain(config.sslCertPath!)
              ..usePrivateKey(config.sslKeyPath!);

        _secureServer = await SecureServerSocket.bind(
          bindAddress,
          config.port,
          context,
          shared: true,
        );
        _secureServer!.listen(_handleConnection);
      } else {
        _server = await ServerSocket.bind(
          bindAddress,
          config.port,
          shared: true,
        );
        _server!.listen(_handleConnection);
      }

      _isRunning = true;
      _startMaintenanceTimer();
      await loadPersistentSessions();
    } catch (e) {
      debugPrint('Failed to start MQTT broker: $e');
      await stop();
      rethrow;
    }
  }

  Future<void> stop() async {
    if (!_isRunning) return;
    _isRunning = false;

    await _stopMaintenance();
    await connectionsManager.dispose(config.enablePersistence);
    await savePersistentSessions();

    // await _server?.drain();
    // await _secureServer?.drain();

    final tasks = <Future>[
      if (_server != null) _server!.close(),
      if (_secureServer != null) _secureServer!.close(),
    ];
    await Future.wait(tasks);

    _isRunning = false;
    debugPrint('MQTT Broker stopped');
  }

  /*
   *  Connection handling
   */

  void _handleConnection(Socket socket) {
    final connection = MqttConnection(socket);
    _setupClientHandlers(connection);
  }

  void _setupClientHandlers(MqttConnection connection) {
    var buffer = <int>[];

    connection.setCallbacks(
      onData: (data) async {
        try {
          buffer.addAll(data);

          while (buffer.isNotEmpty) {
            final packetInfo = _parsePacketLength(buffer);
            if (packetInfo == null) break;

            final totalLength = packetInfo[0];
            if (buffer.length < totalLength) break;

            final packetData = Uint8List.fromList(buffer.sublist(0, totalLength));
            buffer = buffer.sublist(totalLength);

            await _packetHandlerRegistry.handlePacket(packetData, connection);
          }
        } catch (e, stackTrace) {
          debugPrint('Error processing data: $e');
          debugPrint('Stack trace: $stackTrace');
          buffer.clear(); // Clear buffer on error
          await _disconnectClient(connection);
        }
      },
      onDisconnect: () async {
        buffer.clear(); // Clear buffer on disconnect
        await _disconnectClient(connection);
      },
    );
  }

  List<int>? _parsePacketLength(List<int> buffer) {
    if (buffer.isEmpty) return null;

    var multiplier = 1;
    var value = 0;
    var pos = 1;

    while (pos < buffer.length) {
      value += (buffer[pos] & 127) * multiplier;
      multiplier *= 128;

      if (multiplier > 128 * 128 * 128) {
        return null; // Malformed length
      }

      if ((buffer[pos] & 128) == 0) {
        break;
      }

      pos++;
    }

    final remainingLength = value;
    final totalLength = pos + 1 + remainingLength;

    if (totalLength > buffer.length) {
      return null; // Not enough data yet
    }

    return [totalLength, remainingLength];
  }

  Future<void> _disconnectClient(MqttConnection connection) async {
    if (connection.clientId != null) {
      final clientId = connection.clientId!;
      // Check if this is a clean DISCONNECT or abnormal disconnect
      debugPrint(
        '[MqttBroker._disconnectClient](${DateTime.now().toIso8601String()}): clientId=$clientId, isDisposing=${connection.isDisposing}',
      );
      if (!connection.isDisposing) {
        // Abnormal disconnect: publish will message before cleanup
        debugPrint(
          '[MqttBroker._disconnectClient](${DateTime.now().toIso8601String()}): calling notifyClientDisconnected for $clientId',
        );
        await messageManager.notifyClientDisconnected(clientId);
        debugPrint(
          '[MqttBroker._disconnectClient](${DateTime.now().toIso8601String()}): notifyClientDisconnected completed for $clientId',
        );
      }
      await connectionsManager.disconnectClient(clientId);
      debugPrint(
        '[MqttBroker._disconnectClient](${DateTime.now().toIso8601String()}): disconnectClient completed for $clientId',
      );
    } else {
      await connection.disconnect();
    }
  }

  /*
   * Persistent session management
   *
   * The following methods handle saving and loading persistent sessions
   * to and from the file system. Persistent sessions are those with
   * cleanSession set to false.
   */

  Future<void> savePersistentSessions() async {
    try {
      if (!config.enablePersistence) return;

      // Get all persistent sessions (non-clean sessions)
      final persistentSessions = <String, Map<String, dynamic>>{};
      final sessionIds = connectionsManager.getAllSessionIds();

      for (final clientId in sessionIds) {
        final session = connectionsManager.getSession(clientId);
        if (session != null && !session.cleanSession) {
          // Only save non-clean sessions
          persistentSessions[clientId] = session.toJson();
        }
      }

      if (persistentSessions.isEmpty) {
        return;
      }

      // Create the sessions directory if it doesn't exist
      final sessionsDir = Directory(path.dirname(config.persistencePath));
      if (!await sessionsDir.exists()) {
        await sessionsDir.create(recursive: true);
      }

      // Save sessions to file
      final file = File(config.persistencePath);
      final jsonData = jsonEncode(persistentSessions);
      await file.writeAsString(jsonData);
    } catch (_) {}
  }

  Future<void> loadPersistentSessions() async {
    try {
      if (!config.enablePersistence) return;

      final file = File(config.persistencePath);
      if (!await file.exists()) {
        return;
      }

      // Read the file content
      final jsonData = await file.readAsString();
      final Map<String, dynamic> sessionsData = jsonDecode(jsonData);

      // Load each session
      for (final clientId in sessionsData.keys) {
        try {
          final sessionData = sessionsData[clientId] as Map<String, dynamic>;
          final session = MqttSession.fromJson(sessionData);

          // Register the session
          connectionsManager.createSession(clientId, false);
          final newSession = connectionsManager.getSession(clientId);

          if (newSession != null) {
            // Copy properties from loaded session to new session
            newSession.qosLevels.addAll(session.qosLevels);
            newSession.messageId = session.messageId;
            newSession.willMessage = session.willMessage;
            newSession.willTopic = session.willTopic;
            newSession.lastActivity = session.lastActivity;
            newSession.keepAlive = session.keepAlive;
          }
        } catch (_) {}
      }
    } catch (_) {}
  }

  /*
   *  Authentication
   */

  /// Registers credentials for [username].
  ///
  /// [password] may be a plaintext password or an already-hashed value
  /// (i.e. `sha256:`-prefixed, as produced by [hashPassword]). The stored
  /// credential always contains the `sha256:`-prefixed hash; passing an
  /// already-hashed value is idempotent.
  void addCredentials(String username, String password) {
    final stored = password.startsWith(sha256Prefix) ? password : hashPassword(password);
    _credentials[username] = MqttCredentials(username, stored);
  }

  void removeCredentials(String username) {
    _credentials.remove(username);
  }

  Map<String, MqttCredentials> getCredentials() {
    return _credentials;
  }

  /// Authenticates a connection attempt.
  ///
  /// [password] may be a plaintext password or an already-hashed value
  /// (i.e. `sha256:`-prefixed); it is normalized to a `sha256:`-prefixed
  /// hash and compared against the stored hash. Returns `true` when the
  /// credentials match, `false` for an unknown [username], a null
  /// [username]/[password], or a password mismatch. When the broker
  /// config has `allowAnonymous` enabled, authentication always succeeds.
  bool authenticate(String? username, String? password) {
    if (config.allowAnonymous) return true;
    if (username == null || password == null) return false;

    final credential = _credentials[username];
    if (credential == null) return false;

    return verifyPassword(password, credential.password);
  }

  /*
   *  Maintenance
   */
  // TODO(kerberjg): Maintenance should be delegated to a better system for task handling
  Timer? _maintenanceTimer;

  /// flag signaling whether the maintenance is currently being performed.
  bool _isMaintenanceRunning = false;
  Completer<void>? _maintenanceCompleter;

  void _startMaintenanceTimer() {
    _maintenanceTimer = Timer.periodic(Duration(seconds: 60), (_) async {
      await _performMaintenance();
    });
  }

  Future<void> _performMaintenance() async {
    if (_isMaintenanceRunning) {
      debugPrint('Maintenance is already running');
      return;
    }
    _isMaintenanceRunning = true;
    _maintenanceCompleter ??= Completer<void>();

    try {
      performMaintenance();
      await savePersistentSessions();
    } finally {
      _isMaintenanceRunning = false;
      _maintenanceCompleter?.complete();
      _maintenanceCompleter = null;
    }
  }

  void performMaintenance() {
    // Clean up expired messages
    messageManager.cleanupExpiredMessages(config.messageExpiryInterval);
    // Clean up expired sessions
    connectionsManager.cleanupExpiredSessions(config.sessionExpiryInterval);
  }

  Future<void> _stopMaintenance() async {
    _maintenanceTimer?.cancel();
    _maintenanceTimer = null;
    if (_isMaintenanceRunning) {
      debugPrint('Waiting for ongoing maintenance to complete...');
      await _maintenanceCompleter?.future;
      debugPrint('Maintenance completed!');
    }
  }
}
