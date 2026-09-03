import 'dart:convert';
import 'package:crypto/crypto.dart';

class CryptoService {
  /// Hashes input text using SHA-256
  static String hashPassword(String input) {
    if (input.isEmpty) return '';
    final bytes = utf8.encode(input.trim());
    final digest = sha256.convert(bytes);
    return digest.toString();
  }

  /// Verifies if rawInput matches the stored SHA-256 hash
  static bool verifyPassword(String rawInput, String storedHash) {
    if (rawInput.isEmpty || storedHash.isEmpty) return false;
    final hashedInput = hashPassword(rawInput);
    return hashedInput == storedHash;
  }
}
