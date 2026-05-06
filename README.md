# Video Generation App

Flutter mobile app for AI-powered video generation and face-swap workflows.

**Architecture, screens, and where to change code:** see [`DEVELOPER_DOCUMENTATION.md`](DEVELOPER_DOCUMENTATION.md).

## Top priority: install these first

Install the required SDKs/tools in this order:

1. **Flutter SDK (stable, Dart `3.10+`)**
  [Install Flutter](https://docs.flutter.dev/get-started/install)
2. **Android Studio (Android SDK + emulator)**
  [Install Android Studio](https://developer.android.com/studio)
3. **JDK 17** (required by this project)
4. **Xcode** (macOS only, for iOS builds)
  [Install Xcode](https://developer.apple.com/xcode/)
5. **CocoaPods** (macOS only, for iOS dependencies)
  [Install CocoaPods](https://guides.cocoapods.org/using/getting-started.html)

After installation, verify immediately:

```bash
flutter doctor -v
java -version
```

System environment path setup:

- macOS (`~/.zshrc`):

```bash
export PATH="$PATH:$HOME/development/flutter/bin"
```

- Windows (System Environment Variables):
  - Add Flutter SDK `bin` path to `Path` (example: `C:\src\flutter\bin`)
  - Set `JAVA_HOME` to JDK 17 folder (example: `C:\Program Files\Java\jdk-17`)
  - Add `%JAVA_HOME%\bin` to `Path`

## Quick start (after SDK setup)

If your machine setup is already done, run these commands:

```bash
flutter clean
flutter pub get
flutter devices
flutter run
```

Then use the app flow:

1. Pick/capture an image.
2. Pick an input video.
3. Run generation/face-swap.
4. Preview and save output.

## 1) Project requirements

This project is configured with:

- Dart SDK constraint: `^3.10.0` (`pubspec.yaml`)
- Android Java compatibility: `Java 17`
- Android minimum SDK: `24`
- iOS deployment target: `14.0`

## Project structure (high-level)

- `lib/main.dart`: main UI flow and app screens.
- `lib/services/segmind_video_face_swap_service.dart`: Segmind face-swap API integration.
- `lib/services/api_user_messages.dart`: user-friendly error message mapping.
- `lib/services/temporary_image_host.dart`: temporary image upload helper.
- `lib/generated_video_page.dart`: generated video preview screen.
- `lib/video_editor_page.dart`: video editing screen.
- `android/` and `ios/`: platform build and permission configuration.

## 2) macOS setup (Android + iOS)

Install these on macOS:

- Flutter SDK (stable channel, Dart `3.10+`)
- Android Studio (Android SDK + emulator)
- JDK 17
- Xcode (for iOS builds)
- CocoaPods (for iOS dependencies)

Helpful docs:

- [Flutter install docs](https://docs.flutter.dev/get-started/install)
- [Android Studio](https://developer.android.com/studio)
- [Xcode](https://developer.apple.com/xcode/)
- [CocoaPods](https://guides.cocoapods.org/using/getting-started.html)

Verify setup:

```bash
flutter doctor -v
java -version
```

If `flutter` is not recognized on macOS, confirm `flutter/bin` is added to `PATH` in your shell profile and restart terminal.

Install and run from project root:

```bash
flutter clean
flutter pub get
flutter devices
flutter run
```

If iOS pods are missing:

```bash
cd ios
pod install
cd ..
flutter run
```

## 3) Windows setup (Android)

Install these on Windows:

- Flutter SDK (stable channel, Dart `3.10+`) and add `flutter\bin` to `PATH`
- Android Studio (Android SDK + emulator)
- JDK 17 and set `JAVA_HOME`

In Android Studio, install at least one Android SDK platform + build tools, then start an emulator (or connect a device).

Verify setup in PowerShell or Command Prompt:

```bash
flutter --version
flutter doctor -v
java -version
```

If `flutter` is not recognized on Windows, re-check `Path` contains Flutter `bin`, then restart terminal/IDE.

Install and run from project root:

```bash
flutter clean
flutter pub get
flutter devices
flutter run
```

If Android licenses are pending:

```bash
flutter doctor --android-licenses
```

## 4) API key configuration

The app calls external AI APIs. Before using generation features, set your own API keys:

- Segmind key is currently set in `lib/services/segmind_video_face_swap_service.dart` (`kSegmindDefaultApiKey`)

For production/security, avoid hardcoding keys in source; move them to secure runtime config/environment-based loading.

## 5) Common issues

- `**Flutter SDK not found**`: add Flutter to `PATH`, then restart terminal.
- **Android build fails with Java version mismatch**: ensure JDK 17 is active (`java -version`).
- **CocoaPods errors (macOS only)**: run `pod repo update` then `pod install` in `ios/`.
- **No devices found**: start an emulator or connect a physical device with USB debugging enabled.
- **Windows SDK license issues**: run `flutter doctor --android-licenses` and accept all prompts.

## 6) Build release binaries

Android APK:

```bash
flutter build apk --release
```

iOS (macOS + signing required):

```bash
flutter build ios --release
```

## First-day checklist 

- Run `flutter doctor -v` and fix red errors.
- Launch the app on one Android emulator/device.
- Verify image pick, video pick, generation, and save-to-gallery once.
- Read API key section before testing external API flows.
- If iOS work is required, run on one iOS simulator/device as well.

# Specialized_Project
