/// Runs [action] directly on non-web platforms where a single isolate owns
/// [SharedPreferences] journal access.
Future<T> withCrossTabJournalLock<T>(
  String lockName,
  Future<T> Function({required bool nativeLockHeld}) action,
) => action(nativeLockHeld: true);
