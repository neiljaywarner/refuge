import 'dart:io';

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:belong_lints/src/avoid_linear_text_scaler_from_scale_one.dart';
import 'package:belong_lints/src/avoid_unsafe_string_initial.dart';
import 'package:belong_lints/src/avoid_untyped_json_decode_cast.dart';
import 'package:belong_lints/src/avoid_widget_ref_after_await.dart';
import 'package:test/test.dart';

void main() {
  group('avoid_untyped_json_decode_cast', () {
    test('flags Map and List casts, including nullable and json.decode', () {
      final casts = _casts('''
void f(String source) {
  final map = jsonDecode(source) as Map<String, dynamic>;
  final list = jsonDecode(source) as List<dynamic>;
  final maybe = jsonDecode(source) as Map<String, dynamic>?;
  final bare = jsonDecode(source) as List?;
  final codec = json.decode(source) as Map;
  final wrapped = (jsonDecode(source)) as List<int>;
}
''');
      expect(casts.where(isUntypedJsonDecodeCast), hasLength(6));
    });

    test('ignores is-checks, non-json casts, and casts to other types', () {
      final casts = _casts('''
void f(String source) {
  final decoded = jsonDecode(source);
  if (decoded is Map<String, dynamic>) {}
  if (decoded is List) {}
  final text = jsonDecode(source) as String;
  final other = read() as Map<String, dynamic>;
}
''');
      expect(casts.where(isUntypedJsonDecodeCast), isEmpty);
    });
  });

  group('avoid_linear_text_scaler_from_scale_one', () {
    test('flags scale(1) inside TextScaler.linear and ignores other factors', () async {
      final unit = await _resolve('''
class TextScaler {
  const TextScaler.linear(double value);
  double scale(double fontSize) => fontSize;
}

void f(TextScaler scaler, TextScaler other, double sensoryFactor) {
  TextScaler.linear(scaler.scale(1));
  TextScaler.linear(scaler.scale(1.0));
  TextScaler.linear(other.scale(1) * 2);
  TextScaler.linear(2);
  TextScaler.linear(sensoryFactor);
  TextScaler.linear(scaler.scale(2));
  scaler.scale(1);
  TextScaler next = .linear(scaler.scale(1));
  TextScaler plain = .linear(2);
}
''');
      final creations = _collect<InstanceCreationExpression>(unit);
      expect(creations.where(isLinearTextScalerFromScaleOne), hasLength(3));
      final shorthands = _collect<DotShorthandConstructorInvocation>(unit);
      expect(shorthands.where(isDotShorthandLinearTextScalerFromScaleOne), hasLength(1));
    });
  });

  group('avoid_unsafe_string_initial', () {
    test('flags string[0] and substring(0, 1) only', () async {
      final unit = await _resolve('''
void f(String name, List<String> parts) {
  name[0];
  parts[0];
  name.substring(0, 1);
  name.substring(0, 2);
  name.substring(1);
  final numbers = <int>[1];
  numbers[0];
}
''');
      final indexes = _collect<IndexExpression>(unit);
      final slices = _collect<MethodInvocation>(unit);
      expect(indexes.where(isUnsafeStringInitialIndex), hasLength(1));
      expect(slices.where(isUnsafeStringInitialSubstring), hasLength(1));
    });
  });

  group('avoid_widget_ref_after_await', () {
    test('flags WidgetRef after await and ignores guarded, earlier, and Ref uses', () async {
      final unit = await _resolve('''
class WidgetRef {
  Future<void> read() async {}
  void watch() {}
}

class Ref {
  Future<void> read() async {}
}

class BuildContext {
  bool get mounted => true;
}

bool get mounted => true;

class Box {
  bool get mounted => true;

  Future<void> guarded(WidgetRef ref) async {
    await Future<void>.value();
    if (!mounted) return;
    ref.read();
  }
}

Future<void> bad(WidgetRef ref) async {
  await Future<void>.value();
  ref.read();
}

Future<void> before(WidgetRef ref) async {
  ref.read();
  await Future<void>.value();
}

Future<void> startsFuture(WidgetRef ref) async {
  await ref.read();
}

Future<void> contextGuard(WidgetRef ref, BuildContext context) async {
  await Future<void>.value();
  if (!context.mounted) return;
  ref.read();
}

Future<void> positiveGuard(WidgetRef ref, BuildContext context) async {
  await Future<void>.value();
  if (context.mounted) {
    ref.read();
  }
}

Future<void> unmountedBranch(WidgetRef ref, BuildContext context) async {
  await Future<void>.value();
  if (!context.mounted) {
    ref.read();
  }
}

Future<void> notifier(Ref ref) async {
  await Future<void>.value();
  ref.read();
}

void outer(WidgetRef ref) {
  ref.watch();
  Future<void> inner() async {
    await Future<void>.value();
  }
}

Future<void> branchReturns(WidgetRef ref, bool cond) async {
  if (cond) {
    await Future<void>.value();
    return;
  }
  ref.read();
}

Future<void> insideTry(WidgetRef ref) async {
  try {
    await Future<void>.value();
    ref.read();
  } catch (_) {}
}

Future<void> staleGuard(WidgetRef ref, bool stale) async {
  await Future<void>.value();
  if (!mounted || stale) return;
  ref.read();
}

Future<void> andGuard(WidgetRef ref, BuildContext context, bool ready) async {
  await Future<void>.value();
  if (ready && context.mounted) {
    ref.read();
  }
}

Future<void> guardThenLaterAwait(WidgetRef ref) async {
  await Future<void>.value();
  if (!mounted) return;
  await Future<void>.value();
  ref.read();
}

Future<void> mountedThenAwaitInCondition(WidgetRef ref, BuildContext context) async {
  await Future<void>.value();
  if (context.mounted && await Future<bool>.value(true)) {
    ref.read();
  }
}

Future<void> awaitThenMounted(WidgetRef ref, BuildContext context) async {
  await Future<void>.value();
  if (await Future<bool>.value(true) && context.mounted) {
    ref.read();
  }
}
''');
      final names = widgetRefUsesAfterAwait(unit).map(_enclosingName).toSet();
      expect(names, {
        'bad',
        'unmountedBranch',
        'insideTry',
        'guardThenLaterAwait',
        'mountedThenAwaitInCondition',
      });
    });
  });
}

List<AsExpression> _casts(String body) => _collect<AsExpression>(_parse(body));

CompilationUnit _parse(String body) => parseString(content: body).unit;

Future<CompilationUnit> _resolve(String content) async {
  final dir = await Directory.systemTemp.createTemp('belong_lints_');
  try {
    final file = File('${dir.path}/sample.dart');
    await file.writeAsString(content);
    final result = await resolveFile(path: file.path);
    expect(result, isA<ResolvedUnitResult>());
    final resolved = result as ResolvedUnitResult;
    final errors = resolved.diagnostics.where((d) => d.severity == Severity.error);
    expect(errors, isEmpty, reason: errors.map((error) => error.message).join('\n'));
    return resolved.unit;
  } finally {
    await dir.delete(recursive: true);
  }
}

List<T> _collect<T extends AstNode>(AstNode root) {
  final found = <T>[];
  root.accept(_Collect<T>(found));
  return found;
}

class _Collect<T extends AstNode>(this.found) extends GeneralizingAstVisitor<void> {
  final List<T> found;

  @override
  void visitNode(AstNode node) {
    if (node is T) found.add(node);
    super.visitNode(node);
  }
}

String _enclosingName(AstNode node) {
  for (AstNode? current = node; current != null; current = current.parent) {
    if (current is MethodDeclaration) return current.name.lexeme;
    if (current is FunctionDeclaration) return current.name.lexeme;
  }
  return '';
}
