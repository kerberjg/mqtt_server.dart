# Changelog

## 2.0.0 (by @salah-taha)

- Fixed message manager race conditions that caused null pointer exceptions and "future already completed" errors during burst publishes
- Fixed RangeError (end): Invalid value in PUBLISH packet parsing by adding proper multi-byte remaining length decoding and bounds checks
- Improved connection handling with safer cleanup: idempotent connection close, error-tolerant socket operations, and guaranteed removal of closed connections
- Cleaned up sessions and subscriptions on client disconnect (only for clean sessions) and on broker stop, with option to preserve persistent sessions
- Improved QoS message queue processing with lock timeout protection and single retry scheduling per message
- Cleared read buffer on data processing errors and client disconnect
- Added error handling around packet handler dispatch to prevent one bad packet from crashing the broker
- Updated package metadata: description, homepage, repository, issue tracker, and topics
- Added documentation and examples for the MQTT server package

## 1.0.0 (by @salah-taha)

- Initial release of the MQTT Server package
- MQTT 3.1.1 protocol implementation
- Support for QoS levels 0, 1, and 2
- Session persistence functionality
- Authentication system with username/password support
- SSL/TLS secure connection support
- Will message handling
- Retained message support
- Topic wildcards support (+ and #)
- Centralized packet parsing with MqttPacketParser
- Manual JSON serialization for session persistence
- Updated Dart SDK requirement to ^3.0.0 to support records
