import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';

/// Flags a `WidgetRef` use after `await` with no `mounted` check.
///
/// Riverpod [WidgetRef] is tied to the widget. A `Ref` on `Notifier` or
/// `AsyncNotifier` is a different type and is not flagged. An `await` inside a
/// nested function does not count against the outer function.
class AvoidWidgetRefAfterAwait({
  super.name = 'avoid_widget_ref_after_await',
  super.description = 'Flags WidgetRef used after await without a mounted check.',
}) extends AnalysisRule {
  static const LintCode code = LintCode(
    'avoid_widget_ref_after_await',
    'WidgetRef is used after await without checking mounted.',
    correctionMessage:
        'After await, return when !context.mounted or !mounted before using WidgetRef.',
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    registry.addMethodDeclaration(this, _BodyVisitor(this, context));
    registry.addFunctionExpression(this, _BodyVisitor(this, context));
  }
}

/// WidgetRef identifiers in [root] that run after an `await` without a mounted
/// guard. Nested functions are included once, with their own await state.
List<SimpleIdentifier> widgetRefUsesAfterAwait(AstNode root) {
  final found = <SimpleIdentifier>[];
  root.accept(_Entry(found));
  return found;
}

class _BodyVisitor(this.rule, this.context) extends SimpleAstVisitor<void> {
  final AnalysisRule rule;
  final RuleContext context;

  @override
  void visitMethodDeclaration(MethodDeclaration node) => _report(node.body);

  @override
  void visitFunctionExpression(FunctionExpression node) => _report(node.body);

  void _report(FunctionBody body) {
    if (!context.isInLibDir) return;
    if (body is! BlockFunctionBody) return;
    for (final hit in _usesInBlock(body.block, afterAwait: false)) {
      rule.reportAtNode(hit);
    }
  }
}

class _Entry(this.found) extends RecursiveAstVisitor<void> {
  final List<SimpleIdentifier> found;

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    _take(node.body);
    super.visitMethodDeclaration(node);
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    _take(node.body);
    super.visitFunctionExpression(node);
  }

  void _take(FunctionBody body) {
    if (body is BlockFunctionBody) {
      found.addAll(_usesInBlock(body.block, afterAwait: false));
    }
  }
}

List<SimpleIdentifier> _usesInBlock(Block block, {required bool afterAwait}) {
  final found = <SimpleIdentifier>[];
  var suspended = afterAwait;
  for (final statement in block.statements) {
    found.addAll(_usesInStatement(statement, afterAwait: suspended));
    // A mounted return makes the rest of the block safe only until the next await.
    if (suspended && _guardsRestOfBlock(statement)) suspended = false;
    if (_suspendsFollowingStatements(statement)) suspended = true;
  }
  return found;
}

List<SimpleIdentifier> _usesInStatement(Statement statement, {required bool afterAwait}) {
  if (statement is Block) return _usesInBlock(statement, afterAwait: afterAwait);
  if (statement is LabeledStatement) {
    return _usesInStatement(statement.statement, afterAwait: afterAwait);
  }
  if (statement is TryStatement) {
    final found = _usesInBlock(statement.body, afterAwait: afterAwait);
    for (final clause in statement.catchClauses) {
      found.addAll(_usesInBlock(clause.body, afterAwait: afterAwait));
    }
    final finallyBlock = statement.finallyBlock;
    if (finallyBlock != null) {
      found.addAll(_usesInBlock(finallyBlock, afterAwait: afterAwait));
    }
    return found;
  }
  if (statement is IfStatement) return _usesInIf(statement, afterAwait: afterAwait);
  if (statement is SwitchStatement) {
    final found = <SimpleIdentifier>[];
    for (final member in statement.members) {
      found.addAll(_usesInStatementList(_switchStatements(member), afterAwait: afterAwait));
    }
    return found;
  }
  if (statement is WhileStatement) {
    final headerAwaits = _containsAwait(statement.condition);
    return _usesInStatement(statement.body, afterAwait: afterAwait || headerAwaits);
  }
  if (statement is DoStatement) {
    return _usesInStatement(statement.body, afterAwait: afterAwait);
  }
  if (statement is ForStatement) {
    final headerAwaits = statement.awaitKeyword != null || _containsAwait(statement.forLoopParts);
    return _usesInStatement(statement.body, afterAwait: afterAwait || headerAwaits);
  }
  if (!afterAwait) return const [];
  return _unprotectedWidgetRefs(statement);
}

List<SimpleIdentifier> _usesInIf(IfStatement statement, {required bool afterAwait}) {
  if (afterAwait && _trueImpliesMounted(statement.expression)) {
    final found = _usesInStatement(statement.thenStatement, afterAwait: false);
    final elseStatement = statement.elseStatement;
    if (elseStatement != null) {
      found.addAll(_usesInStatement(elseStatement, afterAwait: true));
    }
    return found;
  }
  if (afterAwait && _falseImpliesMounted(statement.expression)) {
    final found = _usesInStatement(statement.thenStatement, afterAwait: true);
    final elseStatement = statement.elseStatement;
    if (elseStatement != null) {
      found.addAll(_usesInStatement(elseStatement, afterAwait: false));
    }
    return found;
  }
  final conditionAwaits = _containsAwait(statement.expression);
  final next = afterAwait || conditionAwaits;
  final found = _usesInStatement(statement.thenStatement, afterAwait: next);
  final elseStatement = statement.elseStatement;
  if (elseStatement != null) {
    found.addAll(_usesInStatement(elseStatement, afterAwait: next));
  }
  return found;
}

/// Walks [statements] with the same sequencing as a block.
List<SimpleIdentifier> _usesInStatementList(
  List<Statement> statements, {
  required bool afterAwait,
}) {
  final found = <SimpleIdentifier>[];
  var suspended = afterAwait;
  for (final statement in statements) {
    found.addAll(_usesInStatement(statement, afterAwait: suspended));
    // A mounted return makes the rest of the block safe only until the next await.
    if (suspended && _guardsRestOfBlock(statement)) suspended = false;
    if (_suspendsFollowingStatements(statement)) suspended = true;
  }
  return found;
}

NodeList<Statement> _switchStatements(SwitchMember member) => switch (member) {
  SwitchCase(:final statements) => statements,
  SwitchDefault(:final statements) => statements,
  SwitchPatternCase(:final statements) => statements,
};

bool _suspendsFollowingStatements(Statement statement) {
  final current = statement is LabeledStatement ? statement.statement : statement;
  if (current is Block ||
      current is IfStatement ||
      current is ForStatement ||
      current is WhileStatement ||
      current is DoStatement ||
      current is TryStatement ||
      current is SwitchStatement) {
    return false;
  }
  return _containsAwait(current);
}

bool _guardsRestOfBlock(Statement statement) {
  if (statement is! IfStatement) return false;
  if (_falseImpliesMounted(statement.expression) && _definitelyAborts(statement.thenStatement)) {
    return true;
  }
  final elseStatement = statement.elseStatement;
  if (elseStatement == null) return false;
  return _trueImpliesMounted(statement.expression) && _definitelyAborts(elseStatement);
}

/// `true` when a true condition means the widget is still mounted, and no
/// `await` in that condition runs after the mounted check.
///
/// `mounted`, `context.mounted`, and `ready && context.mounted` count.
/// `context.mounted && await ready()` does not: the check is stale by the time
/// the branch runs. `await ready() && context.mounted` does.
bool _trueImpliesMounted(Expression expression) {
  final node = _unwrap(expression);
  if (_mountedPolarity(node) == _Mounted.yes) return true;
  if (node is BinaryExpression && node.operator.lexeme == '&&') {
    if (_trueImpliesMounted(node.rightOperand)) return true;
    return _trueImpliesMounted(node.leftOperand) && !_containsAwait(node.rightOperand);
  }
  if (node is BinaryExpression && node.operator.lexeme == '||') {
    return _trueImpliesMounted(node.leftOperand) && _trueImpliesMounted(node.rightOperand);
  }
  return false;
}

/// `true` when a false condition means the widget is still mounted.
///
/// `!mounted` and `!mounted || stale` count, because falling through the `||`
/// requires every disjunct to be false.
bool _falseImpliesMounted(Expression expression) {
  final node = _unwrap(expression);
  if (_mountedPolarity(node) == _Mounted.no) return true;
  if (node is BinaryExpression && node.operator.lexeme == '||') {
    return _falseImpliesMounted(node.leftOperand) || _falseImpliesMounted(node.rightOperand);
  }
  if (node is BinaryExpression && node.operator.lexeme == '&&') {
    return _falseImpliesMounted(node.leftOperand) && _falseImpliesMounted(node.rightOperand);
  }
  return false;
}

bool _definitelyAborts(Statement statement) {
  if (statement is ReturnStatement) return true;
  if (statement is ExpressionStatement && statement.expression is ThrowExpression) return true;
  if (statement is Block && statement.statements.isNotEmpty) {
    return _definitelyAborts(statement.statements.last);
  }
  return false;
}

enum _Mounted { yes, no }

_Mounted? _mountedPolarity(Expression expression) {
  final node = _unwrap(expression);
  if (node is PrefixExpression && node.operator.lexeme == '!') {
    final inner = _mountedPolarity(node.operand);
    if (inner == _Mounted.yes) return _Mounted.no;
    if (inner == _Mounted.no) return _Mounted.yes;
    return null;
  }
  if (_isMountedRead(node)) return _Mounted.yes;
  return null;
}

bool _isMountedRead(Expression expression) {
  final node = _unwrap(expression);
  if (node is SimpleIdentifier && node.name == 'mounted') return true;
  if (node is PropertyAccess && node.propertyName.name == 'mounted') return true;
  if (node is PrefixedIdentifier && node.identifier.name == 'mounted') return true;
  return false;
}

List<SimpleIdentifier> _unprotectedWidgetRefs(AstNode node) {
  final finder = _WidgetRefFinder();
  node.accept(finder);
  return finder.found;
}

class _WidgetRefFinder extends RecursiveAstVisitor<void> {
  final found = <SimpleIdentifier>[];

  @override
  void visitFunctionExpression(FunctionExpression node) {}

  @override
  void visitIfStatement(IfStatement node) {
    if (_trueImpliesMounted(node.expression)) {
      node.elseStatement?.accept(this);
      return;
    }
    if (_falseImpliesMounted(node.expression)) {
      node.thenStatement.accept(this);
      return;
    }
    super.visitIfStatement(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (_isWidgetRef(node.staticType)) found.add(node);
  }
}

bool _isWidgetRef(DartType? type) => type is InterfaceType && type.element.name == 'WidgetRef';

bool _containsAwait(AstNode node) {
  final finder = _AwaitFinder();
  node.accept(finder);
  return finder.found;
}

class _AwaitFinder extends RecursiveAstVisitor<void> {
  var found = false;

  @override
  void visitFunctionExpression(FunctionExpression node) {}

  @override
  void visitAwaitExpression(AwaitExpression node) {
    found = true;
  }
}

Expression _unwrap(Expression expression) {
  var current = expression;
  while (current is ParenthesizedExpression) {
    current = current.expression;
  }
  return current;
}
