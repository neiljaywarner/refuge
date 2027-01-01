# refuge_image_crop_ui

Unchanged Belong 1.0 full-screen image crop page, extracted as a standalone UI package.

This package depends only on Flutter and `crop_your_image`, with no backend or state-management
dependencies.

## Exports

- `RefugeImageCropPage` — full-screen circular (avatar) or square (photo/meme) crop page with
  fixed frame and pinch/drag positioning.
- `ImageCropCopy` — optional tenant copy overrides with Belong 1.0 defaults.

## Usage

```dart
final cropped = await RefugeImageCropPage.show(
  context,
  bytes: photoBytes,
  circular: true,
);
```

Pass `copy: const ImageCropCopy(...)` to customize visible strings for another tenant while keeping
the same layout, keys, and interaction behavior.
