// ignore: avoid_web_libraries_in_flutter
import 'dart:convert';
import 'dart:html' as html;

import 'profile_storage_stub.dart';

export 'profile_storage_stub.dart' show BaseProfileStorage;

class WebProfileStorage implements BaseProfileStorage {
  static const _key = 'belong_member_profile_session';

  @override
  Map<String, dynamic>? load() {
    try {
      final raw = html.window.localStorage[_key];
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) return decoded;
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
        return null;
      }
    } catch (_) {}
    return null;
  }

  @override
  void save(Map<String, dynamic> data) {
    try {
      html.window.localStorage[_key] = jsonEncode(data);
    } catch (_) {}
  }

  @override
  void clear() {
    try {
      html.window.localStorage.remove(_key);
    } catch (_) {}
  }
}

BaseProfileStorage getPlatformProfileStorage() => WebProfileStorage();
