import 'dart:convert';
import 'dart:typed_data';

/// Upper bound for tokeninfo and small JSON API response bodies.
const int maxSmallHttpBodyBytes = 65_536;

/// Reads [stream] as UTF-8 up to [maxBytes]. Larger bodies throw [FormatException].
Future<String> readUtf8BodyBounded(
  Stream<List<int>> stream, {
  int maxBytes = maxSmallHttpBodyBytes,
}) async {
  final builder = BytesBuilder(copy: false);
  await for (final chunk in stream) {
    builder.add(chunk);
    if (builder.length > maxBytes) {
      throw const FormatException('body too large');
    }
  }
  return utf8.decode(builder.takeBytes());
}

/// Discards [stream] without allocating more than [maxBytes].
Future<void> drainHttpBodyBounded(
  Stream<List<int>> stream, {
  int maxBytes = maxSmallHttpBodyBytes,
}) async {
  var length = 0;
  await for (final chunk in stream) {
    length += chunk.length;
    if (length > maxBytes) {
      throw const FormatException('body too large');
    }
  }
}