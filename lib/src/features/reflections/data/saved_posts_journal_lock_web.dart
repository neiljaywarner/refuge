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
/// `navigator.locks` is available, falling back to direct execution otherwise.
Future<T> withCrossTabJournalLock<T>(String lockName, Future<T> Function() action) async {
  final locks = _navigatorLocks();
  if (locks == null) return action();
  late T result;
  Object? caughtError;
  StackTrace? caughtStack;
  var hasError = false;
  final callback = ((JSAny? _) => _runCaptured<T>(
    action,
    onValue: (value) => result = value,
    onError: (error, stack) {
      hasError = true;
      caughtError = error;
      caughtStack = stack;
    },
  ).toJS).toJS;
  final promise = locks.callMethod<JSPromise<JSAny?>>('request'.toJS, lockName.toJS, callback);
  await promise.toDart;
  if (hasError) {
    Error.throwWithStackTrace(caughtError!, caughtStack!);
  }
  return result;
}
