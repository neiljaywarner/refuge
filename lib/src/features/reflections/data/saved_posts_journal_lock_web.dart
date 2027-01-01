import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('navigator')
external JSObject? get _navigator;

JSObject? _navigatorLocks() {
  final nav = _navigator;
  if (nav == null) return null;
  final locks = nav.getProperty<JSAny?>('locks'.toJS);
  if (locks == null || locks.isUndefinedOrNull) return null;
  return locks as JSObject;
}

Future<void> _runCaptured<T>(
  Future<T> Function() action, {
  required void Function(T value) onValue,
  required void Function(Object error, StackTrace stack) onError,
}) async {
  try {
    onValue(await action());
  } on Object catch (error, stack) {
    onError(error, stack);
  }
}

/// Serializes [action] across browser tabs via the Web Locks API when
/// `navigator.locks` is available (Chrome 69+, Edge 79+, Firefox 96+, Safari
/// 15.4+ in secure contexts).
///
/// Passes `nativeLockHeld: false` when `navigator.locks` is unavailable or
/// rejected (for example in non-secure contexts, restricted WebViews, or older
/// browsers) so callers can run their re-read-and-merge-before-write plus
/// post-write verify fallback.
Future<T> withCrossTabJournalLock<T>(
  String lockName,
  Future<T> Function({required bool nativeLockHeld}) action,
) async {
  final locks = _navigatorLocks();
  if (locks == null) return action(nativeLockHeld: false);
  late T result;
  Object? caughtError;
  StackTrace? caughtStack;
  var hasError = false;
  var started = false;
  final callback = ((JSAny? _) {
    started = true;
    return _runCaptured<T>(
      () => action(nativeLockHeld: true),
      onValue: (value) => result = value,
      onError: (error, stack) {
        hasError = true;
        caughtError = error;
        caughtStack = stack;
      },
    ).toJS;
  }).toJS;
  try {
    final promise = locks.callMethod<JSPromise<JSAny?>>('request'.toJS, lockName.toJS, callback);
    await promise.toDart;
  } catch (_) {
    if (!started) return action(nativeLockHeld: false);
    rethrow;
  }
  if (hasError) {
    Error.throwWithStackTrace(caughtError!, caughtStack!);
  }
  return result;
}
