# Development Guide

This document provides information for developers working on the MQTT Server project.

## Project Structure

- `bin/` - Debug and utility scripts
  - `debug_wildcard.dart`
  - `debug_test_timing.dart`
  - `debug_will.dart`
- `lib/` - Main library code
  - `main.dart`
  - `mqtt_server.dart`
  - `src/`
    - `mqtt_broker.dart`
    - `core/`
    - `enums/`
    - `models/`
    - `packet_handlers/`
    - `utils/`
- `test/` - Test suite
  - `*_test.dart`
  - `helpers/`
- `example/` - Example applications
- `pubspec.yaml` - Package configuration
- `README.md` - User documentation

## Debug Scripts

The `bin/` directory contains debug scripts for troubleshooting and testing specific MQTT features. These scripts are standalone executables that can be run directly.

All debug scripts can be run using the Dart run command from the project root.

Each script:
- Starts its own MQTT broker instance
- Uses a random available port
- Creates necessary test clients
- Performs the specific test scenario
- Displays detailed results
- Cleans up resources on completion

### `debug_wildcard.dart`

Tests and debugs wildcard topic matching functionality.

**Purpose:**
- Verify wildcard subscription matching
- Test multi-level wildcards (#)
- Debug topic hierarchy matching
- Check broker state for subscriptions

**Usage:**
```bash
dart run bin/debug_wildcard.dart
```

**What it does:**
- Starts an MQTT broker on a random port
- Creates subscriber and publisher clients
- Subscribes to `sensor/#` wildcard
- Publishes to multiple topic levels:
  - `sensor`
  - `sensor/temperature`
  - `sensor/temperature/indoor`
- Displays broker state and received messages
- Verifies all messages are delivered correctly

**Expected Output:**
- Shows broker subscription state
- Lists topic matching tests
- Displays all received messages with topics and payloads
- Confirms wildcard matching works for all topic levels

---

### `debug_test_timing.dart`

Debugs timing-related issues in message delivery, particularly rapid-fire publishing scenarios.

**Purpose:**
- Reproduce timing issues found in tests
- Debug message queue handling
- Test rapid message publishing
- Verify message delivery timing

**Usage:**
```bash
dart run bin/debug_test_timing.dart
```

**What it does:**
- Uses exact timing patterns from actual test cases
- Creates two clients with test-like naming
- Establishes subscription with proper timing
- Publishes 3 messages in rapid succession
- Collects messages with test-like timeout behavior
- Provides detailed timing information

**Expected Output:**
- Shows message reception with timestamps
- Displays final results after timeout
- Shows results after additional wait period
- Helps identify timing-related message loss

---

### `debug_will.dart`

Tests and debugs Last Will and Testament (LWT) functionality.

**Purpose:**
- Verify LWT message configuration
- Test will message delivery on abnormal disconnect
- Debug raw MQTT protocol implementation
- Test will message topic and payload handling

**Usage:**
```bash
dart run bin/debug_will.dart
```

**What it does:**
- Starts broker and creates subscriber client
- Subscriber subscribes to `will/debug` topic
- Creates raw socket connection (bypassing normal client)
- Manually constructs MQTT CONNECT packet with will message
- Abruptly closes socket to trigger will message
- Verifies will message is published to subscribers

**Expected Output:**
- Shows subscriber connection status
- Displays will message reception
- Confirms will message topic and delivery
- Validates LWT functionality

**Technical Details:**
- Manually constructs MQTT packets according to protocol specification
- Sets will flag in CONNECT packet (flags: 0x06)
- Configures clean session + will flags
- Includes will topic and message in packet

---

## Testing

The project uses Dart's built-in test framework. Tests are located in the `test/` directory.

### Running Tests

```bash
# Run all tests
dart test

# Run a specific test file
dart test test/publish_subscribe_test.dart

# Run tests with coverage
dart test --coverage
```

### Test Structure

- `connect_test.dart` - Connection and authentication tests
- `disconnect_will_test.dart` - Disconnect and will message tests
- `ping_test.dart` - Keep-alive and ping tests
- `publish_subscribe_test.dart` - Pub/sub functionality tests
- `retained_test.dart` - Retained message tests
- `session_persistence_test.dart` - Session persistence tests
- `unsubscribe_test.dart` - Unsubscribe functionality tests
- `wildcard_test.dart` - Wildcard topic matching tests
- `will_qos_retain_test.dart` - Will message QoS and retain tests

### Test Helpers

Common test utilities are available in `test/helpers/test_helpers.dart`:
- `startBroker()` - Start a test broker instance
- `createClient()` - Create MQTT client for testing
- `collectMessages()` - Collect messages from subscriber
- `ensureDisconnected()` - Ensure clean client disconnection
- `stopBroker()` - Clean up broker instance

## Development Workflow

### Setting Up Development Environment

1. Ensure Dart SDK 3.0.0 or higher is installed:
```bash
dart --version
```

2. Install dependencies:
```bash
dart pub get
```

3. Run tests to verify setup:
```bash
dart test
```

### Code Style

This project follows Dart's official style guidelines. Run the analyzer to check for issues:

```bash
dart analyze
```

Format code using:

```bash
dart format .
```

### Adding New Features

1. Create feature implementation in `lib/src/`
2. Add corresponding tests in `test/`
3. Update documentation in `README.md`
4. Add example usage in `example/` if applicable
5. Run all tests to ensure no regressions

### Debugging

Use the debug scripts in `bin/` for:
- Reproducing issues reported by users
- Testing specific MQTT features in isolation
- Understanding broker behavior
- Validating protocol implementation

When debugging issues:
1. Create a minimal reproduction script in `bin/`
2. Test the script to confirm the issue
3. Implement the fix
4. Verify the fix with the debug script
5. Add a proper test case in `test/`

## Architecture Overview

The MQTT server is organized into several key components:

### Core Components

- **MqttBroker** (`lib/src/mqtt_broker.dart`) - Main broker implementation
- **MqttBrokerConfig** (`lib/src/models/mqtt_broker_config.dart`) - Configuration model
- **ConnectionsManager** (`lib/src/core/connections_manager.dart`) - Client connection management
- **MessageManager** (`lib/src/core/message_manager.dart`) - Message routing and delivery

### Protocol Handlers

Each MQTT packet type has a dedicated handler:
- `connect_handler.dart` - CONNECT packet handling
- `publish_handler.dart` - PUBLISH packet handling
- `subscribe_handler.dart` - SUBSCRIBE packet handling
- `unsubscribe_handler.dart` - UNSUBSCRIBE packet handling
- And more...

### Utilities

- `mqtt_packet_parser.dart` - MQTT packet parsing
- `packet_generator.dart` - MQTT packet generation
- `debug_print.dart` - Debug logging utilities

## Contributing

When contributing to this project:

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Add tests for new functionality
5. Ensure all tests pass
6. Update documentation
7. Submit a pull request

## Resources

- [MQTT Specification](http://docs.oasis-open.org/mqtt/mqtt/v3.1.1/mqtt-v3.1.1.html)
- [Dart Documentation](https://dart.dev/guides)
- [Package Documentation](https://pub.dev/packages/mqtt_server)

## License

This project is licensed under the MIT License - see the LICENSE file for details.