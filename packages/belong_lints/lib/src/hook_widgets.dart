import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';

/// Superclass names that call hooks from `build`.
const hookBuildTypeNames = {'HookWidget', 'HookConsumerWidget', 'HookState', 'HookConsumerState'};

/// Widgets whose `builder` callback is invoked from their own `build`.
///
/// Hooks inside that callback belong to the child widget, not to a nested
/// closure of the surrounding `build`.
const hookBuilderTypeNames = {'HookBuilder', 'HookConsumer'};

/// Widget types whose `State.build` may call hooks.
const hookStatefulWidgetTypeNames = {'StatefulHookWidget', 'StatefulHookConsumerWidget'};

/// Superclass names that own a [State] object for a stateful widget.
const stateTypeNames = {'State', 'ConsumerState'};

/// Superclass names for widgets that still use a [State] object.
const statefulWidgetTypeNames = {
  'StatefulWidget',
  'ConsumerStatefulWidget',
  'HookConsumerStatefulWidget',
  'StatefulHookWidget',
  'StatefulHookConsumerWidget',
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

/// `true` when [node] extends a hook widget or hook state, or is a `State`
/// whose widget type is a hook-enabled stateful widget.
bool isHookBuildClass(ClassDeclaration node) {
  final heritage = classHeritageSource(node);
  if (hookBuildTypeNames.any(heritage.contains)) return true;
  if (!isStateClass(node)) return false;
  final widgetName = _stateWidgetTypeName(node);
  if (widgetName == null) return false;
  final widget = _classNamed(node, widgetName);
  if (widget == null) return false;
  return hookStatefulWidgetTypeNames.any(classHeritageSource(widget).contains);
}

String? _stateWidgetTypeName(ClassDeclaration node) {
  final args = node.extendsClause?.superclass.typeArguments?.arguments;
  if (args == null || args.isEmpty) return null;
  final first = args.first;
  if (first is NamedType) return first.name.lexeme;
  return null;
}

ClassDeclaration? _classNamed(AstNode node, String name) {
  final unit = node.thisOrAncestorOfType<CompilationUnit>();
  if (unit == null) return null;
  for (final declaration in unit.declarations) {
    if (declaration is ClassDeclaration && declaration.namePart.typeName.lexeme == name) {
      return declaration;
    }
  }
  return null;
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

/// The inline `builder` callback of a [HookBuilder] or [HookConsumer], if any.
FunctionExpression? hookBuilderCallback(AstNode node) {
  final arguments = switch (node) {
    InstanceCreationExpression() when _isHookBuilderCreation(node) => node.argumentList,
    MethodInvocation() when _isHookBuilderInvocation(node) => node.argumentList,
    _ => null,
  };
  if (arguments == null) return null;
  for (final argument in arguments.arguments) {
    if (argument is! NamedArgument || argument.name.lexeme != 'builder') continue;
    final expression = _unwrapExpression(argument.argumentExpression);
    if (expression is FunctionExpression) return expression;
  }
  return null;
}

bool _isHookBuilderCreation(InstanceCreationExpression node) {
  return hookBuilderTypeNames.contains(node.constructorName.type.name.lexeme);
}

bool _isHookBuilderInvocation(MethodInvocation node) {
  if (!hookBuilderTypeNames.contains(node.methodName.name)) return false;
  final target = node.target;
  return target == null || target is SimpleIdentifier || target is PrefixedIdentifier;
}

Expression _unwrapExpression(Expression expression) {
  var current = expression;
  while (current is ParenthesizedExpression) {
    current = current.expression;
  }
  return current;
}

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
  if (_hasLocalDeclaration(node)) return _locallyDeclaredNonHook(node);
  final element = node.methodName.element;
  if (element == null) return false;
  final uri = element.library?.uri.toString() ?? '';
  if (uri.contains('flutter_hooks')) return false;
  return !_resolvedFunctionCallsHook(element, node.methodName.name);
}

bool _hasLocalDeclaration(MethodInvocation node) {
  final unit = node.thisOrAncestorOfType<CompilationUnit>();
  if (unit == null) return false;
  for (final declaration in unit.declarations) {
    if (declaration is FunctionDeclaration && declaration.name.lexeme == node.methodName.name) {
      return true;
    }
  }
  return false;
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

bool _resolvedFunctionCallsHook(Element element, String name) {
  final library = element.library;
  if (library == null) return true;
  for (final fragment in library.fragments) {
    final path = fragment.source.fullName;
    if (path.isEmpty) continue;
    final file = File(path);
    if (!file.existsSync()) continue;
    try {
      final unit = parseString(content: file.readAsStringSync()).unit;
      for (final declaration in unit.declarations) {
        if (declaration is! FunctionDeclaration) continue;
        if (declaration.name.lexeme != name) continue;
        return _functionBodyCallsHook(declaration.functionExpression.body);
      }
    } on FileSystemException {
      return true;
    }
  }
  return true;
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
