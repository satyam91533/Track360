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
Phone location and trip history, friend sharing and chat, voice calls, and Android-first video calls. See [video calling setup](../docs/VIDEO_CALL_SETUP.md) for Railway and TURN configuration. Vehicle tracking is retired.
