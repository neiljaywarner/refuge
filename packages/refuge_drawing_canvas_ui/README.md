# refuge_drawing_canvas_ui

Unchanged Belong 1.0 feedback drawing canvas, annotation dialog, and screenshot framing helpers,
extracted as a standalone UI package.

This package depends only on Flutter, with no backend, storage, or state-management dependencies.

## Exports

- `FeedbackDrawingCanvas` and `FeedbackDrawingCanvasState` — interactive freehand drawing canvas
  with color palette, fine/bold stroke toggle, undo, clear, and PNG export.
- `FeedbackDrawingDialog` — modal annotation dialog that frames an optional screenshot and returns
  exported PNG bytes.
- `FeedbackDrawingPainter`, `DrawnStroke`, `FeedbackScreenshotFrame` — painting, stroke model, and
  aspect-preserving frame math.
- `largestRepaintBoundary`, `captureRepaintBoundary`, `captureEnclosingScreenshot`,
  `rootFeedbackRepaintBoundaryKey`, `feedbackSheetRepaintBoundaryKey` — screenshot capture helpers.
- `DrawingCanvasCopy` — optional tenant copy overrides with Belong 1.0 defaults.
