import 'dart:math';
import 'dart:typed_data';

/// Generates and validates RFC 9562 UUIDv7 identifiers using byte arithmetic
/// so behavior is identical on both Dart VM and JavaScript (Flutter Web).
abstract final class UuidV7 {
  static final RegExp _uuidV7Pattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  static String generate({DateTime? now, Random? random}) {
    final timestampMs = (now ?? DateTime.now().toUtc()).toUtc().millisecondsSinceEpoch;
    if (timestampMs < 0) {
      throw ArgumentError.value(now, 'now', 'Timestamp must be at or after Unix epoch.');
    }

    final rng = random ?? Random.secure();
    final bytes = Uint8List(16);

    // 48-bit big-endian Unix timestamp in milliseconds (safe on JS 53-bit numbers).
    var ts = timestampMs;
    for (var i = 5; i >= 0; i--) {
      bytes[i] = ts & 0xFF;
      ts = ts ~/ 256;
    }

    for (var i = 6; i < 16; i++) {
      bytes[i] = rng.nextInt(256);
    }

    // Version 7 (0b0111) in high nibble of byte 6.
    bytes[6] = (bytes[6] & 0x0F) | 0x70;
    // RFC 9562 variant (0b10xx) in top two bits of byte 8.
    bytes[8] = (bytes[8] & 0x3F) | 0x80;

    return _formatBytes(bytes);
  }

  static bool isValid(String value) => _uuidV7Pattern.hasMatch(value);

  static String _formatBytes(Uint8List bytes) {
    final buffer = StringBuffer();
    for (var i = 0; i < 16; i++) {
      if (i == 4 || i == 6 || i == 8 || i == 10) {
        buffer.write('-');
      }
      buffer.write(bytes[i].toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }
}
