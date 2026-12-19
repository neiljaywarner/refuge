import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

/// Superclass names that call hooks from `build`.
const hookBuildTypeNames = {'HookWidget', 'HookConsumerWidget', 'HookState', 'HookConsumerState'};

/// Superclass names that own a [State] object for a stateful widget.
const stateTypeNames = {'State', 'ConsumerState'};

/// Superclass names for widgets that still use a [State] object.
const statefulWidgetTypeNames = {
  'StatefulWidget',
  'ConsumerStatefulWidget',
  'HookConsumerStatefulWidget',
};

final _hookName = RegExp(r'^use[A-Z][A-Za-z0-9]*$');

/// The nearest enclosing class, if any.
ClassDeclaration? enclosingClass(AstNode node) {
  for (AstNode? current = node; current != null; current = current.parent) {
    if (current is ClassDeclaration) return current;
  }
  return null;
}

/// Source text of the superclass, mixins, and interfaces on [node].
String classHeritageSource(ClassDeclaration node) {
  final parts = <String>[
    node.extendsClause?.superclass.toSource() ?? '',
    node.withClause?.toSource() ?? '',
    node.implementsClause?.toSource() ?? '',
  ];
  return parts.join(' ');
}

/// `true` when [node] extends a hook widget or hook state.
bool isHookBuildClass(ClassDeclaration node) {
  final heritage = classHeritageSource(node);
  return hookBuildTypeNames.any(heritage.contains);
}

/// `true` when [node] is a `State` / `ConsumerState` subclass.
bool isStateClass(ClassDeclaration node) {
  final superclass = node.extendsClause?.superclass.name.lexeme ?? '';
  return stateTypeNames.contains(superclass);
}

/// `true` when [node] is a stateful widget class.
bool isStatefulWidgetClass(ClassDeclaration node) {
  final superclass = node.extendsClause?.superclass.name.lexeme ?? '';
  return statefulWidgetTypeNames.contains(superclass);
}

/// `true` when [node] sits in a hook class or a stateful widget / state class.
bool insideHookOrStatefulClass(AstNode node) {
  for (AstNode? current = node; current != null; current = current.parent) {
    if (current is! ClassDeclaration) continue;
    if (isHookBuildClass(current) || isStateClass(current) || isStatefulWidgetClass(current)) {
      return true;
    }
  }
  return false;
}

/// `true` when [node] sits in a `State` subclass or a stateful widget class.
bool insideStatefulClass(AstNode node) {
  for (AstNode? current = node; current != null; current = current.parent) {
    if (current is! ClassDeclaration) continue;
    if (isStateClass(current) || isStatefulWidgetClass(current)) return true;
  }
  return false;
}

/// `true` when [node] sits in a hook widget or hook state class.
bool insideHookClass(AstNode node) {
  for (AstNode? current = node; current != null; current = current.parent) {
    if (current is ClassDeclaration && isHookBuildClass(current)) return true;
  }
  return false;
}

/// `true` when [name] follows the `useXxx` hook naming convention.
bool isHookName(String name) => _hookName.hasMatch(name);

/// The invocation that looks like a hook call, or `null`.
MethodInvocation? asHookInvocation(AstNode node) {
  if (node is! MethodInvocation) return null;
  if (!isHookName(node.methodName.name)) return null;
  final target = node.target;
  if (target != null && target is! SimpleIdentifier) return null;
  if (_isNonHookHelper(node)) return null;
  return node;
}

bool _isNonHookHelper(MethodInvocation node) {
  final element = node.methodName.element;
  if (element != null) {
    final uri = element.library?.uri.toString() ?? '';
    return !uri.contains('flutter_hooks');
  }
  return _locallyDeclaredNonHook(node);
}

bool _locallyDeclaredNonHook(MethodInvocation node) {
  final unit = node.thisOrAncestorOfType<CompilationUnit>();
  if (unit == null) return false;
  for (final declaration in unit.declarations) {
    if (declaration is! FunctionDeclaration) continue;
    if (declaration.name.lexeme != node.methodName.name) continue;
    return !_functionBodyCallsHook(declaration.functionExpression.body);
  }
  return false;
}

bool _functionBodyCallsHook(FunctionBody body) {
  final finder = _HookCallSearch();
  body.accept(finder);
  return finder.found;
}

class _HookCallSearch extends RecursiveAstVisitor<void> {
  var found = false;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (isHookName(node.methodName.name) && node.target == null) {
      found = true;
      return;
    }
    super.visitMethodInvocation(node);
  }
}
