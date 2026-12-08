import 'package:mqtt_server/src/utils/credential_hashing.dart';
import 'package:test/test.dart';

void main() {
  group('credential hashing', () {
    test('hashPassword produces sha256-prefixed hex digest', () {
      final hashed = hashPassword('secret');

      expect(hashed, matches(r'^sha256:[0-9a-f]{64}$'));
      // Known SHA256 of 'secret'.
      expect(hashed, 'sha256:2bb80d537b1da3e38bd30361aa855686bde0eacd7162fef6a25fe97bf527a25b');
    });

    test('hashPassword is deterministic', () {
      expect(hashPassword('same'), hashPassword('same'));
    });

    test('verifyPassword matches plaintext against hash', () {
      final hashed = hashPassword('correct horse');

      expect(verifyPassword('correct horse', hashed), isTrue);
    });

    test('verifyPassword rejects wrong plaintext', () {
      final hashed = hashPassword('correct horse');

      expect(verifyPassword('wrong horse', hashed), isFalse);
    });

    test('verifyPassword accepts hash-vs-hash', () {
      final hashed = hashPassword('abc123');

      expect(verifyPassword(hashed, hashed), isTrue);
    });

    test('verifyPassword rejects different hashes', () {
      expect(verifyPassword(hashPassword('a'), hashPassword('b')), isFalse);
    });

    test('sha256Prefix is the documented constant', () {
      expect(sha256Prefix, 'sha256:');
    });
  });
}
