# Refuge Accountability Example (M0)

Standalone local-only New Year goals app (web PWA + Android/iOS) backed by PowerSync local-only tables. No sign-in, no Firebase, and no Serverpod backend required.

## Commands

```bash
cd apps/refuge_accountability_example
flutter pub get
flutter analyze --fatal-infos
flutter test
flutter build web
```

Run locally in Chrome:

```bash
flutter run -d chrome
```
