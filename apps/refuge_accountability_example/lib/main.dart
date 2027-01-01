// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:refuge_accountability_storage/refuge_accountability_storage.dart';

import 'src/accountability_app.dart';
import 'src/accountability_database_path.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dbPath = await resolveAccountabilityDatabasePath();
  final repository = await PowerSyncAccountabilityRepository.open(path: dbPath);

  runApp(
    RefugeAccountabilityApp(
      repository: repository,
      onShareSummary: (summary) => Clipboard.setData(ClipboardData(text: summary)),
    ),
  );
}
