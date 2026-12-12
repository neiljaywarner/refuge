import 'dart:convert';

String encodeStringList(List<String> values) => jsonEncode(values);

List<String> decodeStringList(String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is! List) return const [];
  return [for (final item in decoded) item.toString()];
}

String encodeJsonMap(Map<String, Object?> data) => jsonEncode(data);

Map<String, Object?> decodeJsonMap(String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is! Map) return const {};
  return decoded.map((key, value) => MapEntry(key.toString(), value));
}
