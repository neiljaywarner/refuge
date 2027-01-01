import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

/// Flags `jsonDecode(...) as Map` / `as List` (including nullable variants).
///
/// `jsonDecode` returns `dynamic`. A direct cast throws if the payload is a
/// different JSON shape. Check with `is Map` or `is List` first.
class AvoidUntypedJsonDecodeCast({
  super.name = 'avoid_untyped_json_decode_cast',
  super.description = 'Flags a direct cast of jsonDecode or json.decode to Map or List.',
}) extends AnalysisRule {
  static const LintCode code = LintCode(
    'avoid_untyped_json_decode_cast',
    'Casting jsonDecode directly to Map or List throws on a mismatched payload.',
    correctionMessage:
        'Check the decoded value with is Map or is List, then copy into a typed map or list.',
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    registry.addAsExpression(this, _CastVisitor(this, context));
  }
}

/// `true` when [node] is a direct `jsonDecode` / `json.decode` cast to Map or List.
bool isUntypedJsonDecodeCast(AsExpression node) {
  if (!_isJsonDecode(node.expression)) return false;
  return _isMapOrList(node.type);
}

class _CastVisitor(this.rule, this.context) extends SimpleAstVisitor<void> {
  final AnalysisRule rule;
  final RuleContext context;

  @override
  void visitAsExpression(AsExpression node) {
    if (!context.isInLibDir) return;
    if (isUntypedJsonDecodeCast(node)) rule.reportAtNode(node);
  }
}

bool _isJsonDecode(Expression expression) {
  final node = _unwrap(expression);
  if (node is! MethodInvocation) return false;
  if (node.methodName.name == 'jsonDecode') return true;
  if (node.methodName.name != 'decode') return false;
  final target = node.target;
  return target is SimpleIdentifier && target.name == 'json';
}

bool _isMapOrList(TypeAnnotation type) {
  if (type is! NamedType) return false;
  final name = type.name.lexeme;
  return name == 'Map' || name == 'List';
}

Expression _unwrap(Expression expression) {
  var current = expression;
  while (current is ParenthesizedExpression) {
    current = current.expression;
  }
  return current;
}
