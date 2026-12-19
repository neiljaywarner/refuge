import 'package:analysis_server_plugin/plugin.dart';
import 'package:analysis_server_plugin/registry.dart';

import 'src/avoid_linear_text_scaler_from_scale_one.dart';
import 'src/avoid_unsafe_string_initial.dart';
import 'src/avoid_untyped_json_decode_cast.dart';
import 'src/avoid_widget_ref_after_await.dart';
import 'src/hooks_called_unconditionally.dart';
import 'src/no_print_use_app_logger.dart';
import 'src/prefer_hook_widget.dart';
import 'src/prefer_use_text_editing_controller.dart';

/// Entry point the analysis server loads from this package.
final plugin = BelongLintsPlugin();

/// Belong lint rules.
///
/// `custom_lint` 0.8.1 cannot resolve on this SDK: it stops at analyzer 8,
/// and Dart 3.13 loads plugins through `analysis_server_plugin` instead.
/// These rules are the same checks, on the supported plugin API.
class BelongLintsPlugin extends Plugin {
  @override
  String get name => 'Belong lints';

  @override
  void register(PluginRegistry registry) {
    registry.registerWarningRule(NoPrintUseAppLogger());
    registry.registerWarningRule(PreferUseTextEditingController());
    registry.registerWarningRule(PreferUseFocusNode());
    registry.registerWarningRule(PreferUseScrollController());
    registry.registerWarningRule(PreferUsePageController());
    registry.registerWarningRule(AvoidUntypedJsonDecodeCast());
    registry.registerWarningRule(AvoidLinearTextScalerFromScaleOne());
    registry.registerWarningRule(AvoidUnsafeStringInitial());
    registry.registerWarningRule(AvoidWidgetRefAfterAwait());
    registry.registerWarningRule(HooksCalledUnconditionally());
    registry.registerWarningRule(PreferHookWidget());
  }
}
