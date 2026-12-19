import 'dart:convert';
import 'dart:io';

import 'profile_storage_stub.dart';

export 'profile_storage_stub.dart' show BaseProfileStorage;

/// IO-backed profile session storage.
///
/// Uses a **per-process** filename (`belong_profile_session_<pid>.json`) so
/// concurrent `flutter test` workers do not clobber a shared
/// `belong_profile_session.json` under [Directory.systemTemp] (#688).
class IoProfileStorage implements BaseProfileStorage {
  File? get _file {
    try {
      final dir = Directory.systemTemp;
      return File('${dir.path}/belong_profile_session_${pid}.json');
    } catch (_) {
      return null;
    }
  }

  @override
  Map<String, dynamic>? load() {
    try {
      final f = _file;
      if (f != null && f.existsSync()) {
        final content = f.readAsStringSync();
        final decoded = jsonDecode(content);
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
      final f = _file;
      if (f != null) {
        f.writeAsStringSync(jsonEncode(data));
      }
    } catch (_) {}
  }

  @override
  void clear() {
    try {
      final f = _file;
      if (f != null && f.existsSync()) {
        f.deleteSync();
      }
    } catch (_) {}
  }
}

BaseProfileStorage getPlatformProfileStorage() => IoProfileStorage();
