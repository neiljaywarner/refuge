import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import 'hook_widgets.dart';

/// Flags `use*` hook calls that do not run on every `build`.
///
/// flutter_hooks stores hook state by call order. A hook inside `if`, a loop,
/// `switch`, `try`/`catch`, a ternary, a nested closure, or after an early
/// `return` can skip a slot and attach the next hook to the wrong state.
/// `HookBuilder.builder` and `HookConsumer.builder` are separate hook scopes.
class HooksCalledUnconditionally({
  super.name = 'hooks_called_unconditionally',
  super.description = 'Flags use* hooks that are not called unconditionally at the top of build.',
}) extends AnalysisRule {
  static const LintCode code = LintCode(
    'hooks_called_unconditionally',
    'Hooks must be called unconditionally at the top of build.',
    correctionMessage:
        'Move the hook above branches, loops, try/catch, and returns. '
        'Call it on every build, in the same order.',
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    registry.addMethodDeclaration(this, _BuildVisitor(this, context));
  }
}

/// Hook calls in [root] that violate the unconditional-call rule.
List<MethodInvocation> unconditionalHookViolations(AstNode root) {
  final found = <MethodInvocation>[];
  root.accept(_BuildCollector(found));
  return found;
}

class _BuildVisitor(this.rule, this.context) extends SimpleAstVisitor<void> {
  final AnalysisRule rule;
  final RuleContext context;

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (!context.isInLibDir) return;
    if (node.name.lexeme != 'build') return;
    final clazz = enclosingClass(node);
    if (clazz == null || !isHookBuildClass(clazz)) return;
    for (final hit in _violationsInBuild(node)) {
      rule.reportAtNode(hit);
    }
  }
}

class _BuildCollector(this.found) extends RecursiveAstVisitor<void> {
  final List<MethodInvocation> found;

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (node.name.lexeme == 'build') {
      final clazz = enclosingClass(node);
      if (clazz != null && isHookBuildClass(clazz)) {
        found.addAll(_violationsInBuild(node));
      }
    }
    super.visitMethodDeclaration(node);
  }
}

List<MethodInvocation> _violationsInBuild(MethodDeclaration build) {
  final finder = _ConditionalHookFinder();
  build.body.accept(finder);
  return finder.found;
}

class _ConditionalHookFinder extends RecursiveAstVisitor<void> {
  final found = <MethodInvocation>[];
  var _conditionalDepth = 0;
  var _closureDepth = 0;
  var _afterReturn = false;

  bool get _conditional => _conditionalDepth > 0 || _closureDepth > 0 || _afterReturn;

  @override
  void visitBlock(Block node) {
    final previousAfterReturn = _afterReturn;
    var seenReturn = previousAfterReturn;
    for (final statement in node.statements) {
      final previous = _afterReturn;
      _afterReturn = seenReturn;
      statement.accept(this);
      _afterReturn = previous;
      if (_statementMayAbort(statement)) seenReturn = true;
    }
    _afterReturn = previousAfterReturn;
  }

  @override
  void visitIfStatement(IfStatement node) {
    node.expression.accept(this);
    final caseClause = node.caseClause;
    if (caseClause != null) {
      _insideConditional(() => caseClause.accept(this));
    }
    _insideConditional(() => node.thenStatement.accept(this));
    final elseStatement = node.elseStatement;
    if (elseStatement != null) {
      _insideConditional(() => elseStatement.accept(this));
    }
  }

  @override
  void visitIfElement(IfElement node) {
    node.expression.accept(this);
    final caseClause = node.caseClause;
    if (caseClause != null) {
      _insideConditional(() => caseClause.accept(this));
    }
    _insideConditional(() => node.thenElement.accept(this));
    final elseElement = node.elseElement;
    if (elseElement != null) {
      _insideConditional(() => elseElement.accept(this));
    }
  }

  @override
  void visitConditionalExpression(ConditionalExpression node) {
    node.condition.accept(this);
    _insideConditional(() => node.thenExpression.accept(this));
    _insideConditional(() => node.elseExpression.accept(this));
  }

  @override
  void visitBinaryExpression(BinaryExpression node) {
    node.leftOperand.accept(this);
    final operator = node.operator.lexeme;
    if (operator == '&&' || operator == '||' || operator == '??') {
      _insideConditional(() => node.rightOperand.accept(this));
      return;
    }
    node.rightOperand.accept(this);
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    node.leftHandSide.accept(this);
    if (node.operator.lexeme == '??=') {
      _insideConditional(() => node.rightHandSide.accept(this));
      return;
    }
    node.rightHandSide.accept(this);
  }

  @override
  void visitForStatement(ForStatement node) {
    _insideConditional(() {
      node.forLoopParts.accept(this);
      node.body.accept(this);
    });
  }

  @override
  void visitForElement(ForElement node) {
    _insideConditional(() {
      node.forLoopParts.accept(this);
      node.body.accept(this);
    });
  }

  @override
  void visitWhileStatement(WhileStatement node) {
    _insideConditional(() {
      node.condition.accept(this);
      node.body.accept(this);
    });
  }

  @override
  void visitDoStatement(DoStatement node) {
    _insideConditional(() {
      node.body.accept(this);
      node.condition.accept(this);
    });
  }

  @override
  void visitSwitchStatement(SwitchStatement node) {
    node.expression.accept(this);
    _insideConditional(() {
      for (final member in node.members) {
        member.accept(this);
      }
    });
  }

  @override
  void visitSwitchExpression(SwitchExpression node) {
    node.expression.accept(this);
    _insideConditional(() {
      for (final member in node.cases) {
        member.accept(this);
      }
    });
  }

  @override
  void visitTryStatement(TryStatement node) {
    _insideConditional(() {
      node.body.accept(this);
      for (final clause in node.catchClauses) {
        clause.accept(this);
      }
      node.finallyBlock?.accept(this);
    });
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    _closureDepth++;
    node.body.accept(this);
    _closureDepth--;
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (_visitHookBuilder(node, node.argumentList)) return;
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final hook = asHookInvocation(node);
    if (hook != null && _conditional) found.add(hook);
    node.target?.accept(this);
    node.typeArguments?.accept(this);
    if (_visitHookBuilder(node, node.argumentList)) return;
    if (node.isNullAware) {
      _insideConditional(() => node.argumentList.accept(this));
      return;
    }
    node.argumentList.accept(this);
  }

  /// Visits a hook-builder callback as its own `build` scope.
  ///
  /// Returns `true` when [node] is a recognized hook builder.
  bool _visitHookBuilder(AstNode node, ArgumentList arguments) {
    final callback = hookBuilderCallback(node);
    if (callback == null) return false;
    for (final argument in arguments.arguments) {
      if (argument is NamedArgument && argument.name.lexeme == 'builder') {
        continue;
      }
      argument.accept(this);
    }
    _analyzeHookScope(callback.body);
    return true;
  }

  void _analyzeHookScope(FunctionBody body) {
    final previousConditionalDepth = _conditionalDepth;
    final previousClosureDepth = _closureDepth;
    final previousAfterReturn = _afterReturn;
    _conditionalDepth = 0;
    _closureDepth = 0;
    _afterReturn = false;
    body.accept(this);
    _conditionalDepth = previousConditionalDepth;
    _closureDepth = previousClosureDepth;
    _afterReturn = previousAfterReturn;
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    node.target?.accept(this);
    if (node.isNullAware) {
      _insideConditional(() => node.propertyName.accept(this));
      return;
    }
    node.propertyName.accept(this);
  }

  @override
  void visitIndexExpression(IndexExpression node) {
    node.target?.accept(this);
    if (node.isNullAware) {
      _insideConditional(() => node.index.accept(this));
      return;
    }
    node.index.accept(this);
  }

  @override
  void visitCascadeExpression(CascadeExpression node) {
    node.target.accept(this);
    if (node.isNullAware) {
      _insideConditional(() {
        for (final section in node.cascadeSections) {
          section.accept(this);
        }
      });
      return;
    }
    for (final section in node.cascadeSections) {
      section.accept(this);
    }
  }

  void _insideConditional(void Function() visit) {
    _conditionalDepth++;
    visit();
    _conditionalDepth--;
  }
}

bool _statementMayAbort(Statement statement) {
  final finder = _AbortFinder();
  statement.accept(finder);
  return finder.found;
}

class _AbortFinder extends RecursiveAstVisitor<void> {
  var found = false;
  var _caughtThrowDepth = 0;

  @override
  void visitFunctionExpression(FunctionExpression node) {}

  @override
  void visitReturnStatement(ReturnStatement node) {
    found = true;
  }

  @override
  void visitThrowExpression(ThrowExpression node) {
    if (_caughtThrowDepth == 0) found = true;
  }

  @override
  void visitTryStatement(TryStatement node) {
    final catches = node.catchClauses.isNotEmpty;
    if (catches) _caughtThrowDepth++;
    node.body.accept(this);
    if (catches) _caughtThrowDepth--;
    for (final clause in node.catchClauses) {
      clause.accept(this);
    }
    node.finallyBlock?.accept(this);
  }
}
