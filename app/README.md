# Track360 Flutter client

This folder contains the initial Flutter application source and package manifest.

## Generate platform folders
Install Flutter, then from this folder run:

```bash
flutter create . --platforms=android,ios,web,windows
flutter pub get
flutter run
```

The Flutter CLI generates the native platform scaffolding. See the official [Flutter create guide](https://docs.flutter.dev/reference/create-new-app).

## Current scope
The current app is a navigation and UI preview. It does not yet access GPS, display a live map, record trips, connect to a backend, or track hardware devices.
