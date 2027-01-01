import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';

/// Flags grapheme-unsafe initial extraction: `string[0]` and `substring(0, 1)`.
///
/// Those take one UTF-16 code unit. An emoji or a combined character splits in
/// half. List indexes and longer slices (`substring(0, 80)`) are left alone.
class AvoidUnsafeStringInitial({
  super.name = 'avoid_unsafe_string_initial',
  super.description = 'Flags string[0] and substring(0, 1) used as a character.',
}) extends AnalysisRule {
  static const LintCode code = LintCode(
    'avoid_unsafe_string_initial',
    'string[0] and substring(0, 1) split emoji and combined characters.',
    correctionMessage: 'Use characters.first from package:characters for the first grapheme.',
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    registry.addIndexExpression(this, _IndexVisitor(this, context));
    registry.addMethodInvocation(this, _SubstringVisitor(this, context));
  }
}

/// `true` when [node] indexes a `String` with the literal `0`.
bool isUnsafeStringInitialIndex(IndexExpression node) {
  if (!_isLiteralInt(node.index, 0)) return false;
  return _isCoreString(node.realTarget.staticType);
}

/// `true` when [node] is `string.substring(0, 1)`.
bool isUnsafeStringInitialSubstring(MethodInvocation node) {
  if (node.methodName.name != 'substring') return false;
  final target = node.realTarget;
  if (target == null || !_isCoreString(target.staticType)) return false;
  final args = node.argumentList.arguments;
  if (args.length != 2) return false;
  return _isPositionalInt(args[0], 0) && _isPositionalInt(args[1], 1);
}

class _IndexVisitor(this.rule, this.context) extends SimpleAstVisitor<void> {
  final AnalysisRule rule;
  final RuleContext context;

  @override
  void visitIndexExpression(IndexExpression node) {
    if (!context.isInLibDir) return;
    if (isUnsafeStringInitialIndex(node)) rule.reportAtNode(node);
  }
}

class _SubstringVisitor(this.rule, this.context) extends SimpleAstVisitor<void> {
  final AnalysisRule rule;
  final RuleContext context;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (!context.isInLibDir) return;
    if (isUnsafeStringInitialSubstring(node)) rule.reportAtNode(node);
  }
}

bool _isCoreString(DartType? type) => type is InterfaceType && type.isDartCoreString;

bool _isPositionalInt(Argument argument, int value) {
  if (argument is NamedArgument) return false;
  return _isLiteralInt(argument.argumentExpression, value);
}

bool _isLiteralInt(Expression expression, int value) {
  final node = _unwrap(expression);
  return node is IntegerLiteral && node.value == value;
}

Expression _unwrap(Expression expression) {
  var current = expression;
  while (current is ParenthesizedExpression) {
    current = current.expression;
  }
  return current;
}
