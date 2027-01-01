import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Resolves the local-only PowerSync SQLite path for web and mobile platforms.
Future<String> resolveAccountabilityDatabasePath() async {
  if (kIsWeb) {
    return 'refuge_accountability_m0.db';
  }
  final docsDir = await getApplicationDocumentsDirectory();
  return p.join(docsDir.path, 'refuge_accountability_m0.db');
}
