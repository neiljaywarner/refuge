import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import 'hook_widgets.dart';

const _exemptMixins = {
  'TickerProviderStateMixin',
  'SingleTickerProviderStateMixin',
  'AutomaticKeepAliveClientMixin',
  'WidgetsBindingObserver',
};

const _lifecycleMethods = {
  'didUpdateWidget',
  'didChangeDependencies',
  'didChangeAppLifecycleState',
  'didChangeMetrics',
  'didChangePlatformBrightness',
  'didChangeLocales',
  'didChangeTextScaleFactor',
  'didChangeAccessibilityFeatures',
  'didHaveMemoryPressure',
  'didChangeViewFocus',
  'activate',
  'deactivate',
  'reassemble',
};

const _controllerTypes = {
  'TextEditingController',
  'FocusNode',
  'ScrollController',
  'PageController',
};

const _simpleTypes = {'bool', 'int', 'double', 'num', 'String'};

/// Flags `State` classes that only hold simple fields or the common controllers.
///
/// Tickers, keep-alive, `WidgetsBindingObserver`, `didUpdateWidget`, and
/// `didChangeDependencies` still need a `State` object. Everything else in that
/// narrow set can move to `HookWidget` / `HookConsumerWidget`.
class PreferHookWidget({
  super.name = 'prefer_hook_widget',
  super.description = 'Flags State classes that only manage simple state or controllers.',
}) extends AnalysisRule {
  static const LintCode code = LintCode(
    'prefer_hook_widget',
    'This State class only manages simple state or controllers.',
    correctionMessage:
        'Use HookWidget or HookConsumerWidget with useState and the matching '
        'use*Controller / useFocusNode hook.',
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    registry.addClassDeclaration(this, _ClassVisitor(this, context));
  }
}

/// `State` classes in [root] that should be hook widgets.
List<ClassDeclaration> preferHookWidgetClasses(AstNode root) {
  final found = <ClassDeclaration>[];
  root.accept(_ClassCollector(found));
  return found;
}

/// `true` when [node] is a narrow `State` class that hooks can replace.
bool isPreferHookWidgetClass(ClassDeclaration node) {
  if (!isStateClass(node)) return false;
  if (_hasExemptHeritage(node)) return false;
  if (_overridesLifecycle(node)) return false;
  if (!_lifecycleBodiesAreSimple(node)) return false;
  return _onlySimpleStateOrControllers(node);
}

class _ClassVisitor(this.rule, this.context) extends SimpleAstVisitor<void> {
  final AnalysisRule rule;
  final RuleContext context;

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    if (!context.isInLibDir) return;
    if (isPreferHookWidgetClass(node)) rule.reportAtToken(node.namePart.typeName);
  }
}

class _ClassCollector(this.found) extends RecursiveAstVisitor<void> {
  final List<ClassDeclaration> found;

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    if (isPreferHookWidgetClass(node)) found.add(node);
    super.visitClassDeclaration(node);
  }
}

bool _hasExemptHeritage(ClassDeclaration node) {
  final heritage = classHeritageSource(node);
  return _exemptMixins.any(heritage.contains);
}

bool _overridesLifecycle(ClassDeclaration node) {
  for (final member in node.body.members) {
    if (member is MethodDeclaration && _lifecycleMethods.contains(member.name.lexeme)) {
      return true;
    }
  }
  return false;
}

bool _lifecycleBodiesAreSimple(ClassDeclaration node) {
  final fields = _managedFields(node);
  for (final member in node.body.members) {
    if (member is! MethodDeclaration) continue;
    final name = member.name.lexeme;
    if (name == 'initState' && !_isSimpleInitState(member, fields)) return false;
    if (name == 'dispose' && !_isSimpleDispose(member, fields)) return false;
  }
  return true;
}

bool _onlySimpleStateOrControllers(ClassDeclaration node) {
  var sawManagedField = false;
  for (final member in node.body.members) {
    if (member is! FieldDeclaration) continue;
    if (member.isStatic) continue;
    for (final variable in member.fields.variables) {
      final kind = _fieldKind(member.fields.type, variable);
      if (kind == _FieldKind.complex) return false;
      if (kind == _FieldKind.managed) sawManagedField = true;
    }
  }
  return sawManagedField;
}

enum _FieldKind { managed, complex }

_FieldKind _fieldKind(TypeAnnotation? type, VariableDeclaration variable) {
  final typeName = _typeName(type);
  if (typeName != null) {
    if (_controllerTypes.contains(typeName) || _simpleTypes.contains(typeName)) {
      return _FieldKind.managed;
    }
    if (_isSimpleCollection(type)) return _FieldKind.managed;
    return _FieldKind.complex;
  }
  final initializer = variable.initializer;
  if (initializer == null) return _FieldKind.complex;
  if (_isSimpleInitializer(initializer) || _createsAllowedController(initializer)) {
    return _FieldKind.managed;
  }
  return _FieldKind.complex;
}

String? _typeName(TypeAnnotation? type) {
  if (type is NamedType) return type.name.lexeme;
  return null;
}

bool _isSimpleCollection(TypeAnnotation? type) {
  if (type is! NamedType) return false;
  final name = type.name.lexeme;
  if (name != 'List' && name != 'Set' && name != 'Map') return false;
  final args = type.typeArguments?.arguments ?? const <TypeAnnotation>[];
  if (args.isEmpty) return false;
  return args.every((argument) => _simpleTypes.contains(_typeName(argument)));
}

bool _isSimpleInitializer(Expression expression) {
  final node = _unwrap(expression);
  if (node is BooleanLiteral ||
      node is IntegerLiteral ||
      node is DoubleLiteral ||
      node is StringLiteral ||
      node is NullLiteral) {
    return true;
  }
  if (node is ListLiteral) {
    return node.elements.every((element) {
      if (element is Expression) return _isSimpleInitializer(element);
      return false;
    });
  }
  return false;
}

bool _createsAllowedController(Expression expression) {
  final node = _unwrap(expression);
  if (node is InstanceCreationExpression) {
    return _controllerTypes.contains(node.constructorName.type.name.lexeme);
  }
  if (node is MethodInvocation && node.target == null) {
    return _controllerTypes.contains(node.methodName.name);
  }
  return false;
}

bool _isSimpleInitState(MethodDeclaration method, _ManagedFields fields) {
  final body = method.body;
  if (body is EmptyFunctionBody) return true;
  if (body is! BlockFunctionBody) return false;
  for (final statement in body.block.statements) {
    if (!_isSimpleInitStatement(statement, fields)) return false;
  }
  return true;
}

bool _isSimpleInitStatement(Statement statement, _ManagedFields fields) {
  if (statement is ExpressionStatement) {
    return _isSuperInit(statement.expression) ||
        _isSimpleAssignment(statement.expression, fields) ||
        _isControllerListen(statement.expression, fields);
  }
  if (statement is VariableDeclarationStatement) {
    return statement.variables.variables.every((variable) {
      final initializer = variable.initializer;
      return initializer == null ||
          _isSimpleInitializer(initializer) ||
          _createsAllowedController(initializer);
    });
  }
  return false;
}

bool _isSimpleDispose(MethodDeclaration method, _ManagedFields fields) {
  final body = method.body;
  if (body is EmptyFunctionBody) return true;
  if (body is! BlockFunctionBody) return false;
  for (final statement in body.block.statements) {
    if (!_isSimpleDisposeStatement(statement, fields)) return false;
  }
  return true;
}

bool _isSimpleDisposeStatement(Statement statement, _ManagedFields fields) {
  if (statement is! ExpressionStatement) return false;
  return _isSuperDispose(statement.expression) ||
      _isControllerDisposeOrListen(statement.expression, fields);
}

bool _isSuperInit(Expression expression) {
  final node = _unwrap(expression);
  return node is MethodInvocation &&
      node.target is SuperExpression &&
      node.methodName.name == 'initState';
}

bool _isSuperDispose(Expression expression) {
  final node = _unwrap(expression);
  return node is MethodInvocation &&
      node.target is SuperExpression &&
      node.methodName.name == 'dispose';
}

bool _isSimpleAssignment(Expression expression, _ManagedFields fields) {
  final node = _unwrap(expression);
  if (node is! AssignmentExpression) return false;
  final name = _receiverName(node.leftHandSide);
  if (name == null || !fields.managed.contains(name)) return false;
  return _isSimpleInitializer(node.rightHandSide) || _createsAllowedController(node.rightHandSide);
}

bool _isControllerListen(Expression expression, _ManagedFields fields) {
  final node = _unwrap(expression);
  if (node is! MethodInvocation || node.methodName.name != 'addListener') return false;
  final name = _receiverName(node.target);
  return name != null && fields.controllers.contains(name);
}

bool _isControllerDisposeOrListen(Expression expression, _ManagedFields fields) {
  final node = _unwrap(expression);
  if (node is! MethodInvocation) return false;
  final name = node.methodName.name;
  if (name != 'dispose' && name != 'removeListener' && name != 'addListener') return false;
  final receiver = _receiverName(node.target);
  return receiver != null && fields.controllers.contains(receiver);
}

String? _receiverName(Expression? expression) {
  if (expression == null) return null;
  final node = _unwrap(expression);
  if (node is SimpleIdentifier) return node.name;
  if (node is PrefixedIdentifier && node.prefix.name == 'this') return node.identifier.name;
  if (node is PropertyAccess && node.target is ThisExpression) return node.propertyName.name;
  return null;
}

_ManagedFields _managedFields(ClassDeclaration node) {
  final managed = <String>{};
  final controllers = <String>{};
  for (final member in node.body.members) {
    if (member is! FieldDeclaration || member.isStatic) continue;
    for (final variable in member.fields.variables) {
      final kind = _fieldKind(member.fields.type, variable);
      if (kind != _FieldKind.managed) continue;
      managed.add(variable.name.lexeme);
      final typeName = _typeName(member.fields.type);
      if (typeName != null && _controllerTypes.contains(typeName)) {
        controllers.add(variable.name.lexeme);
      } else if (variable.initializer != null && _createsAllowedController(variable.initializer!)) {
        controllers.add(variable.name.lexeme);
      }
    }
  }
  return _ManagedFields(managed, controllers);
}

class _ManagedFields(this.managed, this.controllers) {
  final Set<String> managed;
  final Set<String> controllers;
}

Expression _unwrap(Expression expression) {
  var current = expression;
  while (current is ParenthesizedExpression) {
    current = current.expression;
  }
  return current;
}
