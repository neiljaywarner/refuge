import 'package:flutter/foundation.dart';

/// Tenant-overridable copy for [FeedbackDrawingCanvas] and [FeedbackDrawingDialog],
/// defaulting to Belong 1.0 strings.
@immutable
class DrawingCanvasCopy {
  const DrawingCanvasCopy({
    this.dialogTitle = 'Draw / Annotate Feedback',
    this.closeTooltip = 'Close drawing',
    this.screenshotPrompt = 'Annotating a screenshot of this screen. Draw on it, then attach.',
    this.blankPrompt = 'Circle a button, point out an issue, or draw what you expected.',
    this.cancelLabel = 'Cancel',
    this.attachLabel = 'Attach Scribble',
    this.fineStrokeTooltip = 'Fine stroke',
    this.boldStrokeTooltip = 'Bold stroke',
    this.undoTooltip = 'Undo stroke',
    this.clearTooltip = 'Clear canvas',
    this.canvasLabelPrefix = 'Feedback drawing canvas',
  });

  final String dialogTitle;
  final String closeTooltip;
  final String screenshotPrompt;
  final String blankPrompt;
  final String cancelLabel;
  final String attachLabel;
  final String fineStrokeTooltip;
  final String boldStrokeTooltip;
  final String undoTooltip;
  final String clearTooltip;
  final String canvasLabelPrefix;
}
