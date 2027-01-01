// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:refuge_accountability_core/refuge_accountability_core.dart';
import 'package:refuge_accountability_storage/refuge_accountability_storage.dart';
import 'package:refuge_accountability_ui/refuge_accountability_ui.dart';

import 'accountability_home_screen.dart';

/// Root widget for the standalone Refuge Accountability M0 example app.
class RefugeAccountabilityApp extends StatelessWidget {
  const RefugeAccountabilityApp({
    required this.repository,
    this.calibrationEngine,
    this.onShareSummary,
    this.shareBaseUri,
    this.initialSharedCardInput,
    super.key,
  });

  final AccountabilityRepository repository;
  final CalibrationEngine? calibrationEngine;
  final ShareSummaryHandler? onShareSummary;
  final Uri? shareBaseUri;
  final String? initialSharedCardInput;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Refuge Accountability — Calm New Year Goals',
    debugShowCheckedModeBanner: false,
    theme: RefugeAccountabilityTheme.light(),
    home: AccountabilityHomeScreen(
      repository: repository,
      calibrationEngine: calibrationEngine,
      onShareSummary: onShareSummary ?? _defaultShareHandler,
      shareBaseUri: shareBaseUri,
      initialSharedCardInput: initialSharedCardInput,
    ),
  );

  static Future<void> _defaultShareHandler(String summary) async {}
}
