import 'dart:math';

import 'package:cryptography/cryptography.dart';

class PinService {
  static const int _iterations = 120000;
  static const int _saltLength = 16;
  static const int _keyLength = 32;
  static final Pbkdf2 _pbkdf2 = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: _iterations,
    bits: _keyLength * 8,
  );

  Future<String> hashPin(String pin) async {
    _validatePin(pin);
    final random = Random.secure();
    final salt = List<int>.generate(_saltLength, (_) => random.nextInt(256));
    final key = await _pbkdf2.deriveKey(
      secretKey: SecretKey(pin.codeUnits),
      nonce: salt,
    );
    final digest = await key.extractBytes();
    return 'pbkdf2-sha256:$_iterations:${_encodeHex(salt)}:${_encodeHex(digest)}';
  }

  Future<bool> verifyPin(String pin, String encoded) async {
    if (!RegExp(r'^\d{4,12}$').hasMatch(pin)) return false;
    final parts = encoded.split(':');
    if (parts.length != 4 ||
        parts[0] != 'pbkdf2-sha256' ||
        int.tryParse(parts[1]) != _iterations) {
      return false;
    }

    final salt = _decodeHex(parts[2]);
    final expected = _decodeHex(parts[3]);
    if (salt == null || salt.length != _saltLength || expected == null) return false;
    final key = await _pbkdf2.deriveKey(
      secretKey: SecretKey(pin.codeUnits),
      nonce: salt,
    );
    final actual = await key.extractBytes();
    if (actual.length != expected.length) return false;
    var difference = 0;
    for (var index = 0; index < actual.length; index++) {
      difference |= actual[index] ^ expected[index];
    }
    return difference == 0;
  }

  void _validatePin(String pin) {
    if (!RegExp(r'^\d{4,12}$').hasMatch(pin)) {
      throw const FormatException('PIN must contain 4 to 12 digits.');
    }
  }

  static String _encodeHex(List<int> bytes) =>
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

  static List<int>? _decodeHex(String value) {
    if (value.length.isOdd || !RegExp(r'^[0-9a-f]+$').hasMatch(value)) return null;
    return [
      for (var index = 0; index < value.length; index += 2)
        int.parse(value.substring(index, index + 2), radix: 16),
    ];
  }
}
