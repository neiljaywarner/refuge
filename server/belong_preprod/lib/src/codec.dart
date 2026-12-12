import 'dart:convert';

String encodeStringList(List<String> values) => jsonEncode(values);

List<String> decodeStringList(String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is! List) return const [];
  return [for (final item in decoded) item.toString()];
}

String encodeJsonMap(Map<String, Object?> data) => jsonEncode(data);

String encodeRevisionMap(Map<String, int> revisions) => jsonEncode(revisions);

Map<String, int> decodeRevisionMap(String raw) {
  if (raw.trim().isEmpty) return const {};
  final decoded = jsonDecode(raw);
  if (decoded is! Map) return const {};
  final revisions = <String, int>{};
  for (final entry in decoded.entries) {
    final value = entry.value;
    if (value is num) revisions['${entry.key}'] = value.toInt();
  }
  return revisions;
}

Map<String, Object?> decodeJsonMap(String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is! Map) return const {};
  return decoded.map((key, value) => MapEntry(key.toString(), value));
}
