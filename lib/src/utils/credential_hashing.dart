import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Prefix used to identify hashed passwords.
const String sha256Prefix = 'sha256:';

/// Hashes a plaintext password with SHA256 and returns it as a hex string
/// prefixed with `sha256:`.
///
/// Example: `hashPassword('abc')` returns `'sha256:ba7816bf...'`.
String hashPassword(String plain) {
  final bytes = utf8.encode(plain);
  final digest = sha256.convert(bytes);
  return '$sha256Prefix$digest';
}

/// Verifies a password against a stored credential.
///
/// [plainOrHashed] may be a plaintext password or an already-hashed value
/// (i.e. `sha256:`-prefixed). [stored] must be a `sha256:`-prefixed hash.
///
/// Returns `true` when the normalized value of [plainOrHashed] matches
/// [stored], `false` otherwise.
bool verifyPassword(String plainOrHashed, String stored) {
  final candidate =
      plainOrHashed.startsWith(sha256Prefix) ? plainOrHashed : hashPassword(plainOrHashed);
  return candidate == stored;
}
