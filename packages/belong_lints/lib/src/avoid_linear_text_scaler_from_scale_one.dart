import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';

/// Flags `TextScaler.linear(...scale(1)...)`.
///
/// [TextScaler.scale] of `1` is only a linear estimate. Wrapping that number in
/// [TextScaler.linear] drops a non-linear platform curve (iOS Dynamic Type).
/// Keep the original [TextScaler] and multiply inside `scale`.
class AvoidLinearTextScalerFromScaleOne({
  super.name = 'avoid_linear_text_scaler_from_scale_one',
  super.description = 'Flags TextScaler.linear built from TextScaler.scale(1).',
}) extends AnalysisRule {
  static const LintCode code = LintCode(
    'avoid_linear_text_scaler_from_scale_one',
    'TextScaler.linear(scaler.scale(1)) flattens non-linear text scaling.',
    correctionMessage:
        'Keep the original TextScaler. Use it directly, or multiply inside scale(fontSize).',
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    registry.addInstanceCreationExpression(this, _CreationVisitor(this, context));
    registry.addDotShorthandConstructorInvocation(this, _ShorthandVisitor(this, context));
  }
}

/// `true` when [node] is `TextScaler.linear` and an argument calls `scale(1)`.
bool isLinearTextScalerFromScaleOne(InstanceCreationExpression node) {
  final constructor = node.constructorName;
  if (constructor.type.name.lexeme != 'TextScaler') return false;
  if (constructor.name?.name != 'linear') return false;
  return argumentListContainsScaleOfOne(node.argumentList);
}

/// `true` when a dot-shorthand `.linear(...)` is a `TextScaler` and calls `scale(1)`.
bool isDotShorthandLinearTextScalerFromScaleOne(DotShorthandConstructorInvocation node) {
  if (node.constructorName.name != 'linear') return false;
  final type = node.staticType;
  if (type is! InterfaceType || type.element.name != 'TextScaler') return false;
  return argumentListContainsScaleOfOne(node.argumentList);
}

/// `true` when any argument contains a `scale(1)` or `scale(1.0)` call.
bool argumentListContainsScaleOfOne(ArgumentList arguments) {
  final finder = _ScaleOneFinder();
  for (final argument in arguments.arguments) {
    argument.argumentExpression.accept(finder);
    if (finder.found) return true;
  }
  return false;
}

class _CreationVisitor(this.rule, this.context) extends SimpleAstVisitor<void> {
  final AnalysisRule rule;
  final RuleContext context;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (!context.isInLibDir) return;
    if (isLinearTextScalerFromScaleOne(node)) rule.reportAtNode(node);
  }
}

class _ShorthandVisitor(this.rule, this.context) extends SimpleAstVisitor<void> {
  final AnalysisRule rule;
  final RuleContext context;

  @override
  void visitDotShorthandConstructorInvocation(DotShorthandConstructorInvocation node) {
    if (!context.isInLibDir) return;
    if (isDotShorthandLinearTextScalerFromScaleOne(node)) rule.reportAtNode(node);
  }
}

class _ScaleOneFinder extends RecursiveAstVisitor<void> {
  var found = false;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (_isScaleOfOne(node)) found = true;
    super.visitMethodInvocation(node);
  }
}

bool _isScaleOfOne(MethodInvocation node) {
  if (node.methodName.name != 'scale') return false;
  if (node.argumentList.arguments.length != 1) return false;
  final argument = node.argumentList.arguments.single;
  if (argument is NamedArgument) return false;
  return _isOne(argument.argumentExpression);
}

bool _isOne(Expression expression) {
  final node = _unwrap(expression);
  if (node is IntegerLiteral && node.value == 1) return true;
  if (node is DoubleLiteral && node.value == 1) return true;
  return false;
}

Expression _unwrap(Expression expression) {
  var current = expression;
  while (current is ParenthesizedExpression) {
    current = current.expression;
  }
  return current;
}
