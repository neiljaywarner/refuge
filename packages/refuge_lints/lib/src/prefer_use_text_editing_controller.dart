import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import 'hook_widgets.dart';

/// In hook widgets, prefer `useTextEditingController` over a raw
/// `TextEditingController` that the widget must dispose by hand.
///
/// Stateful widgets that already dispose their controllers are left alone.
/// pyramid_lint `dispose_controllers` covers that case.
class PreferUseTextEditingController extends AnalysisRule {
  static const LintCode code = LintCode(
    'prefer_use_text_editing_controller',
    'Use useTextEditingController instead of TextEditingController() in a hook widget.',
    correctionMessage:
        'Create the controller with useTextEditingController() in build. '
        'Hooks dispose it.',
    severity: DiagnosticSeverity.WARNING,
  );

  PreferUseTextEditingController()
    : super(
        name: 'prefer_use_text_editing_controller',
        description:
            'Hook widgets should create text controllers with '
            'useTextEditingController.',
      );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    registry.addInstanceCreationExpression(this, _Visitor(this, context));
    registry.addMethodInvocation(this, _Visitor(this, context));
  }
}

/// Prefer `useFocusNode` over a raw `FocusNode` in hook widgets and `State`.
class PreferUseFocusNode({
  super.name = 'prefer_use_focus_node',
  super.description = 'Prefer useFocusNode over a manually disposed FocusNode.',
}) extends AnalysisRule {
  static const LintCode code = LintCode(
    'prefer_use_focus_node',
    'Use useFocusNode instead of allocating and disposing FocusNode by hand.',
    correctionMessage: 'Create the focus node with useFocusNode() in a hook widget build.',
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    final visitor = _ControllerVisitor(
      this,
      context,
      typeName: 'FocusNode',
      hookWidgetsOnly: false,
    );
    registry.addInstanceCreationExpression(this, visitor);
    registry.addMethodInvocation(this, visitor);
  }
}

/// Prefer `useScrollController` over a raw `ScrollController`.
class PreferUseScrollController({
  super.name = 'prefer_use_scroll_controller',
  super.description = 'Prefer useScrollController over a manually disposed ScrollController.',
}) extends AnalysisRule {
  static const LintCode code = LintCode(
    'prefer_use_scroll_controller',
    'Use useScrollController instead of allocating and disposing ScrollController by hand.',
    correctionMessage: 'Create the controller with useScrollController() in a hook widget build.',
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    final visitor = _ControllerVisitor(
      this,
      context,
      typeName: 'ScrollController',
      hookWidgetsOnly: false,
    );
    registry.addInstanceCreationExpression(this, visitor);
    registry.addMethodInvocation(this, visitor);
  }
}

/// Prefer `usePageController` over a raw `PageController`.
class PreferUsePageController({
  super.name = 'prefer_use_page_controller',
  super.description = 'Prefer usePageController over a manually disposed PageController.',
}) extends AnalysisRule {
  static const LintCode code = LintCode(
    'prefer_use_page_controller',
    'Use usePageController instead of allocating and disposing PageController by hand.',
    correctionMessage: 'Create the controller with usePageController() in a hook widget build.',
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    final visitor = _ControllerVisitor(
      this,
      context,
      typeName: 'PageController',
      hookWidgetsOnly: false,
    );
    registry.addInstanceCreationExpression(this, visitor);
    registry.addMethodInvocation(this, visitor);
  }
}

/// `true` when [node] constructs [typeName].
bool createsController(AstNode node, String typeName) {
  if (node is InstanceCreationExpression) {
    return node.constructorName.type.name.lexeme == typeName;
  }
  if (node is MethodInvocation && node.target == null) {
    return node.methodName.name == typeName;
  }
  return false;
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule, this.context);

  final AnalysisRule rule;
  final RuleContext context;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) => _maybeReport(node);

  @override
  void visitMethodInvocation(MethodInvocation node) => _maybeReport(node);

  void _maybeReport(AstNode node) {
    if (!context.isInLibDir) return;
    if (!createsController(node, 'TextEditingController')) return;
    if (!insideHookClass(node)) return;
    rule.reportAtNode(node);
  }
}

class _ControllerVisitor(
  this.rule,
  this.context, {
  required this.typeName,
  required this.hookWidgetsOnly,
}) extends SimpleAstVisitor<void> {
  final AnalysisRule rule;
  final RuleContext context;
  final String typeName;
  final bool hookWidgetsOnly;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) => _maybeReport(node);

  @override
  void visitMethodInvocation(MethodInvocation node) => _maybeReport(node);

  void _maybeReport(AstNode node) {
    if (!context.isInLibDir) return;
    if (!createsController(node, typeName)) return;
    if (hookWidgetsOnly) {
      if (!insideHookClass(node)) return;
    } else if (!insideHookOrStatefulClass(node)) {
      return;
    }
    rule.reportAtNode(node);
  }
}
