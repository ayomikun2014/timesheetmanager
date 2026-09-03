import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/core/services/crypto_service.dart';

/// Guards the primitives the worker password-change flow relies on:
/// a stored hash must verify against the right password and reject others,
/// which is what makes "current password is incorrect" trustworthy.
void main() {
  group('CryptoService', () {
    test('a hash verifies against the password that produced it', () {
      final hash = CryptoService.hashPassword('correct-horse');
      expect(CryptoService.verifyPassword('correct-horse', hash), isTrue);
    });

    test('a hash rejects any other password', () {
      final hash = CryptoService.hashPassword('correct-horse');
      expect(CryptoService.verifyPassword('wrong-horse', hash), isFalse);
      expect(CryptoService.verifyPassword('Correct-Horse', hash), isFalse);
      expect(CryptoService.verifyPassword('', hash), isFalse);
    });

    test('hashing is stable, so a saved password still verifies later', () {
      expect(
        CryptoService.hashPassword('repeat-me'),
        CryptoService.hashPassword('repeat-me'),
      );
    });

    test('different passwords produce different hashes', () {
      expect(
        CryptoService.hashPassword('one'),
        isNot(CryptoService.hashPassword('two')),
      );
    });

    test('surrounding whitespace is ignored', () {
      final hash = CryptoService.hashPassword('  spaced  ');
      expect(CryptoService.verifyPassword('spaced', hash), isTrue);
    });

    test('nothing verifies against an empty stored hash', () {
      expect(CryptoService.verifyPassword('anything', ''), isFalse);
    });
  });
}
