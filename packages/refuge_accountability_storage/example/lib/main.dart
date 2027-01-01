// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:refuge_accountability_core/refuge_accountability_core.dart';
import 'package:refuge_accountability_storage/refuge_accountability_storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final repository = await PowerSyncAccountabilityRepository.open(
    path: 'refuge_accountability_storage_example.db',
  );
  runApp(StorageExampleApp(repository: repository));
}

/// Runs the storage package in isolation against its own local PowerSync file.
class StorageExampleApp extends StatelessWidget {
  const StorageExampleApp({required this.repository, super.key});

  final AccountabilityRepository repository;

  @override
  Widget build(BuildContext context) =>
      MaterialApp(home: StorageExampleHome(repository: repository));
}

class StorageExampleHome extends StatefulWidget {
  const StorageExampleHome({required this.repository, super.key});

  final AccountabilityRepository repository;

  @override
  State<StorageExampleHome> createState() => _StorageExampleHomeState();
}

class _StorageExampleHomeState extends State<StorageExampleHome> {
  String _status = 'Loading';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final enabled = await widget.repository.isModuleEnabled();
    final states = await widget.repository.readLatestStates();
    if (!mounted) {
      return;
    }
    setState(() {
      _status = enabled
          ? 'Enabled, ${states.length} goal(s)'
          : 'Opt-in is off, ${states.length} goal(s)';
    });
  }

  Future<void> _enableAndSave() async {
    await widget.repository.setModuleEnabled(enabled: true);
    final goal = AccountabilityGoal.create(
      title: 'Storage example walk',
      visibility: GoalVisibility.withFriend,
    );
    await widget.repository.createGoal(goal);
    await widget.repository.saveCheckIn(
      CheckIn.create(
        goalId: goal.id,
        status: CheckInStatus.needGrace,
        privateNote: 'Private note stays local',
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Storage example')),
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_status),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _enableAndSave,
            child: const Text('Enable and save grace check-in'),
          ),
        ],
      ),
    ),
  );
}
