# Video Generation — Project documentation

**Flutter app for AI video face swap (Segmind) with playback, optional trim/color export (FFmpeg), and gallery save.**

This document explains what the project does, how pieces connect, and where to change code when you want a **visible** difference in the app. For machine setup (Flutter, Android Studio, Xcode), see [`README.md`](README.md).

### For professors / markers (30-second brief)

| Question | Answer in this repo |
|----------|---------------------|
| **What was built?** | A **Flutter client**: gallery pick → upload → **Segmind** face-swap API → local playback → optional **FFmpeg** trim/color export and gallery save. |
| **What is third-party?** | **Segmind** (model/API), **Litterbox** (temporary URLs), Flutter/plugins (`video_player`, `video_trimmer`, `ffmpeg_kit_flutter_new`, `gal`, `http`). |
| **What is “yours” in the project sense?** | App architecture, UI/UX, orchestration (upload + API + parsing + navigation), error handling, history persistence, editor/export pipeline integration. |
| **How to verify it runs?** | Follow [`README.md`](README.md): `flutter pub get` → `flutter run` on a device/emulator; exercise Create → Face swap → player → optional Studio → Export. |
| **Main limitations** | Requires network + valid Segmind key/credits; Litterbox links are public and time-limited; FFmpeg export not on web/desktop (Windows/Linux); quality/cost governed by Segmind, not local training. |
| **Ethics** | Face-swap can be sensitive; documentation assumes **consent** and lawful use of images/video; API keys and media should not be exposed in public submissions. |

---

## Contents

| Section | What you’ll learn |
|---------|-------------------|
| [1. Project at a glance](#1-project-at-a-glance) | Purpose, stack, screens, security |
| [2. How the app works (flow)](#2-how-the-app-works-flow) | Step-by-step path from gallery to saved video |
| [3. Repository map](#3-repository-map) | Which folder/file does what |
| [4. Module reference](#4-module-reference) | Classes, responsibilities, main APIs |
| [5. Customization quick reference](#5-customization-quick-reference) | One table: change → effect |
| [6. Code snapshots (copy-paste locations)](#6-code-snapshots-copy-paste-locations) | Exact snippets to edit |
| [7. Academic supplement](#7-academic-supplement-for-reports--reviewers) | Contribution vs vendors, limits, testing checklist, references |

The short **For professors / markers** block at the top summarizes §7; use §7 when you need detail for a write-up or defense.

---

## 1. Project at a glance

### 1.1 What you’re looking at

The user picks a **video** and a **face photo**. The app uploads both to a **temporary file host** (Litterbox) so they become **public URLs**. Those URLs are sent to **Segmind’s Video Face Swap API**. Segmind returns a **new video**; the app saves it locally and opens a **full-screen player**. From there the user can open **Studio** to **trim**, apply **color looks**, pick **aspect ratio**, and **export** an MP4 to Photos/Downloads.

> **Plain English:** Gallery → short-lived web links → cloud AI swaps the face → you watch and optionally re-edit the file on the device.

### 1.2 Tech stack

| Area | Technology |
|------|------------|
| Framework | Flutter (Dart 3.10+) |
| Face swap API | Segmind `videofaceswap` (`http` JSON POST) |
| Temporary hosting | Litterbox (multipart upload) |
| Playback | `video_player` |
| Trimming UI | `video_trimmer` |
| Export encoding | `ffmpeg_kit_flutter_new` (iOS / Android / macOS) |
| Save to gallery | `gal` + `path_provider` |

### 1.3 Screens (what users see)

| Screen | Title in UI | Source file | Role |
|--------|-------------|-------------|------|
| **Create** | “Create” / “Segmind face swap” | `lib/main.dart` | Pick video & image, upload, run face swap |
| **Your video** | “Your video” | `lib/generated_video_page.dart` | Play result, speed/loop/mute, open editor |
| **Studio** | “Studio” / “Trim, look & FFmpeg export” | `lib/video_editor_page.dart` | Trim range, look presets, export |

Extra: **⋮ menu → Response history** on Create lists past Segmind runs stored on device.

### 1.4 Security & privacy (read first)

- **API key:** Segmind authentication is configured in `lib/services/segmind_video_face_swap_service.dart`. Do not commit real keys to public repositories; use env/flavors or secure storage for production.
- **Uploaded media:** Litterbox URLs are **public** for the retention window you configure (default `24h`). Only use media you are allowed to process.
- **Credits / billing:** Segmind errors (401, 403, 406, 429, etc.) are mapped to user-visible messages in `lib/services/api_user_messages.dart`.

---

## 2. How the app works (flow)

### 2.1 Diagram

```mermaid
flowchart LR
  A[Pick video + image] --> B[Upload to Litterbox]
  B --> C[Public URLs]
  C --> D[POST Segmind face swap]
  D --> E[Decode response to MP4]
  E --> F[GeneratedVideoPage]
  F --> G{Edit?}
  G -->|Yes| H[VideoEditorPage]
  G -->|No| I[Done]
  H --> J[FFmpeg export optional]
  J --> K[Gallery / Downloads]
```

### 2.2 Step-by-step

1. **Create:** User taps **Choose video** / **Choose image** → `ImagePicker` → files upload via `uploadXFileToPublicUrl` → progress bars and “Public URL (ready)”.
2. **Face swap:** User taps **Face swap** → `SegmindVideoFaceSwapService.videoFaceSwapToTempFile` POSTs JSON → response parsed to bytes → file written under app Documents (`segmind_faceswap/`).
3. **Player:** `GeneratedVideoPage.file` plays the MP4; user can change speed, loop, mute, immersive mode, etc.
4. **Studio (optional):** **Edit** opens `VideoEditorPage` with a local `File` (downloads first if the page was opened with a network URL).
5. **Export:** **Export** runs `FFmpegVideoExport.exportSegment` when FFmpeg is available; otherwise trim-only via `video_trimmer`. `saveExportedVideoToGalleryAndDownloads` copies to Photos and/or Downloads.

### 2.3 Persistence on disk

| Data | Location (typical) |
|------|---------------------|
| Segmind request history | `Documents/segmind_response_history.json` |
| Face-swap output videos | `Documents/segmind_faceswap/*.mp4` |
| Editor export temp | App temp dir; Downloads copy named `studio_export_*.mp4` |

---

## 3. Repository map

Focus on `lib/` (application code):

```
lib/
├── main.dart                    # Create screen, app root widget
├── app_theme.dart               # Colors, theme, page transitions, Hero tag
├── generated_video_page.dart    # Result player + Edit entry
├── video_editor_page.dart       # Studio: trim, look, export
├── video_look_preview.dart      # GPU color preview (Studio)
├── widgets/
│   └── shimmer_sweep.dart       # Loading shimmer on Create preview
└── services/
    ├── segmind_video_face_swap_service.dart  # Segmind API + history
    ├── temporary_image_host.dart             # Litterbox upload
    ├── api_user_messages.dart                # Friendly errors
    ├── ffmpeg_video_export.dart              # FFmpeg args, presets
    ├── save_exported_video.dart              # Gal + Downloads
    └── video_download.dart                   # URL → temp file for editor
```

Platform projects: `android/`, `ios/` — permissions, min SDK, pods (see `README.md`).

---

## 4. Module reference

### 4.1 Entry point & theme — `main.dart`, `app_theme.dart`

| Symbol | Role |
|--------|------|
| `main()` | `WidgetsFlutterBinding.ensureInitialized()` → `runApp(MyApp())` |
| `MyApp` | `MaterialApp` with `AppTheme.dark()`, home: `FaceSwapCreatePage` |
| `FaceSwapCreatePage` | Full create flow: pick, upload, face swap, history menu |
| `AppTheme.dark()` | Material 3 dark theme, seed color from `accentDeep` |
| `AppTheme.fadeSlideRoute` | Fade + slide when opening player/editor |
| `AppTheme.scaffoldGradientBackground` | Gradient behind scaffolds |
| `AppTheme.previewHeroTag` | Must match `Hero` on Create preview and player |

### 4.2 Create screen logic — `lib/main.dart` (state class)

| Concern | Important members / methods |
|---------|------------------------------|
| Media pick | `_pickVideoFromGallery`, `_pickImageFromGallery` (`ImagePicker`) |
| Upload | `uploadXFileToPublicUrl` with `onProgress` → progress UI |
| Preview | `_videoPreviewController`, `_buildSourcePreview`, `_buildImagePreview` |
| Swap | `_onFaceSwap` → `videoFaceSwapToTempFile` → `GeneratedVideoPage.file` |
| History | `_showSegmindResponseHistory`, `_segmind.loadResponseHistory()` |
| UI pieces | `_SectionHeader`, `_FloatingEmptyHint`, `_AnimatedFaceSwapCta`, `ShimmerSweep` |

### 4.3 Segmind service — `lib/services/segmind_video_face_swap_service.dart`

| Symbol | Role |
|--------|------|
| `kSegmindVideoFaceSwapUrl` | API endpoint string |
| `kSegmindDefaultApiKey` | Default `x-api-key` (override via constructor) |
| `videoFaceSwapToTempFile` | Builds JSON payload, POST, parses video bytes, saves MP4, updates history |
| `loadResponseHistory` / `clearResponseHistory` | Read/write `segmind_response_history.json` |
| `SegmindResponseRecord` | One history row (time, payload, status, path or error) |
| `SegmindApiException` | Thrown on bad HTTP or unparseable body |
| `_extractVideoBytes` | Handles raw video, JSON fields, hex, base64, follow-up URL fetch |

**Payload parameters** (defaults in method signature; not all exposed in UI): `faceRestore`, `inputFacesIndex`, `sourceFacesIndex`, `faceRestoreVisibility`, `codeformerWeight`, `detectGenderInput`, `detectGenderSource`, `frameLoadCap`, `base64`. Changing them changes **server-side** behavior and the **downloaded face-swap video**.

### 4.4 Upload host — `lib/services/temporary_image_host.dart`

| Symbol | Role |
|--------|------|
| `uploadXFileToPublicUrl` | Multipart POST to Litterbox; returns trimmed URL string |
| `TemporaryImageHostException` | Upload or response parsing failures |

Tunable: `request.fields['time']` (retention), endpoint URI.

### 4.5 User-facing errors — `lib/services/api_user_messages.dart`

| Function | Role |
|----------|------|
| `userMessageForUpload` | Maps Litterbox errors to short strings |
| `userMessageForSegmind` | Maps HTTP status + body hints (credits, face, etc.) |

### 4.6 Result player — `lib/generated_video_page.dart`

| Symbol | Role |
|--------|------|
| `GeneratedVideoPage.network` / `.file` | `VideoPlayerController` from URL or path |
| Playback | Play/pause, scrub, skip, speed (`_speedSteps`), loop, mute |
| Chrome / immersive | Toolbar visibility, system UI, orientation lock |
| `_openVideoEditor` | Ensures local file → `VideoEditorPage` |

### 4.7 Studio (editor) — `lib/video_editor_page.dart`

| Symbol | Role |
|--------|------|
| `Trimmer` | Loads video, `TrimViewer` filmstrip, start/end ms |
| `_save` | `FFmpegVideoExport.exportSegment` or trim-only fallback |
| `_computeMaxTrimSegment` | Caps max selectable segment length for the filmstrip |
| Look / aspect | `VideoLookPreset`, `ExportAspectPreset`, intensity slider, compare split |

### 4.8 FFmpeg export — `lib/services/ffmpeg_video_export.dart`

| Symbol | Role |
|--------|------|
| `VideoLookPreset` / `ExportAspectPreset` | Enums driving `-vf` filters and crop sizes |
| `exportSegment` | Builds FFmpeg CLI: trim (`-ss`, `-t`), optional `-vf`, copy vs re-encode |
| `_vfFor` / `_aspectVfFor` | Filter strings for look + aspect |

**Platforms:** FFmpeg path disabled on web, Windows, Linux (returns `pluginMissing`).

### 4.9 GPU preview — `lib/video_look_preview.dart`

| Symbol | Role |
|--------|------|
| `wrapVideoLookPreview` | `ColorFiltered` matrix × intensity (Studio preview) |
| `buildSplitLookPreview` | Before/after split |

Preview is **approximate** vs final FFmpeg output; tune both if you want them to match closely.

### 4.10 Save & download — `save_exported_video.dart`, `video_download.dart`

| Symbol | Role |
|--------|------|
| `saveExportedVideoToGalleryAndDownloads` | `Gal.putVideo` + copy to Downloads |
| `ExportedVideoSaveSummary` | Snackbar text + paths |
| `downloadVideoToTempFile` | GET URL → `video_edit_*.mp4` for editor |

### 4.11 Widget — `lib/widgets/shimmer_sweep.dart`

`ShimmerSweep(active: …)` — horizontal shine overlay on Create video preview while swapping (when preview is ready).

---

## 5. Customization quick reference

| Where | What to edit | What changes in the app |
|-------|----------------|-------------------------|
| `segmind_video_face_swap_service.dart` | `kSegmindDefaultApiKey`, URL, `videoFaceSwapToTempFile` defaults | Auth, errors, face-swap **output** quality/which face |
| `main.dart` `_onFaceSwap` | Extra named args on `videoFaceSwapToTempFile` | Same as above without changing service defaults |
| `temporary_image_host.dart` | `time`, endpoint | URL lifetime; upload reliability for Segmind |
| `ffmpeg_video_export.dart` | `-crf`, `-preset`, `-b:a`, `_vfFor`, `_aspectVfFor` | **Exported** file quality, color, crop |
| `generated_video_page.dart` | `_speedSteps` | Speed cycle on **Your video** |
| `video_editor_page.dart` | `_computeMaxTrimSegment` divisor | Max trim window in **Studio** |
| `app_theme.dart` | `ink`, `surface`, `accent`, … | Global look |
| `video_look_preview.dart` | Color matrices | **Studio preview** tone |
| `save_exported_video.dart` | `studio_export_` prefix | Downloaded filename |
| `shimmer_sweep.dart` | Animation `duration` | Shimmer speed on Create |

---

## 6. Code snapshots (copy-paste locations)

Paths are relative to the project root. Line numbers move as the code changes—search for the symbol names below.

### 6.1 Segmind URL, key, and payload defaults

**File:** `lib/services/segmind_video_face_swap_service.dart`

```dart
const String kSegmindVideoFaceSwapUrl =
    'https://api.segmind.com/v1/videofaceswap';

const String kSegmindDefaultApiKey = '<use-your-key>';

Future<File> videoFaceSwapToTempFile({
  required String sourceImgUrl,
  required String videoInputUrl,
  bool faceRestore = true,
  String inputFacesIndex = '0',
  String sourceFacesIndex = '0',
  num faceRestoreVisibility = 1,
  num codeformerWeight = 0.95,
  String detectGenderInput = 'no',
  String detectGenderSource = 'no',
  int frameLoadCap = 0,
  bool base64 = false,
}) async { /* builds payload + POST */ }
```

**Visible effect:** Face-swap result video and error messages on **Create**.

---

### 6.2 Override Segmind args from the Create screen

**File:** `lib/main.dart` — method `_onFaceSwap`

```dart
final file = await _segmind.videoFaceSwapToTempFile(
  sourceImgUrl: _imagePublicUrl!,
  videoInputUrl: _videoPublicUrl!,
  // inputFacesIndex: '1',
  // codeformerWeight: 0.85,
);
```

---

### 6.3 Litterbox retention

**File:** `lib/services/temporary_image_host.dart`

```dart
request.fields['reqtype'] = 'fileupload';
request.fields['time'] = '24h'; // e.g. 1h, 12h, 24h, 72h per host rules
```

---

### 6.4 FFmpeg encode quality (Studio export)

**File:** `lib/services/ffmpeg_video_export.dart` — inside `exportSegment`

```dart
args.addAll([
  '-vf', vf,
  '-c:v', 'libx264',
  '-preset', 'fast',
  '-crf', '23',
  '-c:a', 'aac',
  '-b:a', '128k',
]);
```

---

### 6.5 Look & aspect filters (export)

**File:** `lib/services/ffmpeg_video_export.dart` — `_vfFor`, `_aspectVfFor`

```dart
case VideoLookPreset.vivid:
  return 'eq=contrast=${_mix(1.0, 1.15, t)}:'
      'saturation=${_mix(1.0, 1.2, t)}:'
      'brightness=${_mix(0.0, 0.02, t)}';

case ExportAspectPreset.reel9x16:
  return 'scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920';
```

---

### 6.6 Playback speed steps

**File:** `lib/generated_video_page.dart`

```dart
static const List<double> _speedSteps = [
  0.5, 0.75, 1.0, 1.25, 1.5, 2.0,
];
```

---

### 6.7 Trim window cap (Studio filmstrip)

**File:** `lib/video_editor_page.dart`

```dart
Duration _computeMaxTrimSegment(Duration total) {
  final t = total.inMilliseconds;
  if (t <= 0) return const Duration(seconds: 3);
  final maxMs = (t / 1.42).floor();
  final clamped = maxMs.clamp(200, t);
  return Duration(milliseconds: clamped);
}
```

---

### 6.8 Theme colors

**File:** `lib/app_theme.dart`

```dart
static const Color ink = Color(0xFF07070B);
static const Color surface = Color(0xFF12121A);
static const Color accent = Color(0xFFB4A5FF);
static const Color accentDeep = Color(0xFF7C3AED);
static const Color mint = Color(0xFF5EEAD4);
```

---

### 6.9 Shimmer animation

**File:** `lib/widgets/shimmer_sweep.dart`

```dart
_c = AnimationController(
  vsync: this,
  duration: const Duration(milliseconds: 2400),
)..repeat();
```

---

### 6.10 Studio GPU preview matrices

**File:** `lib/video_look_preview.dart` — adjust `_vividMatrix`, `_warmMatrix`, `_coolMatrix`, `_grayscaleMatrix` for preview; mirror intent in `ffmpeg_video_export.dart` `_vfFor` for export.

---

### 6.11 Export filename prefix

**File:** `lib/services/save_exported_video.dart`

```dart
final name = 'studio_export_${DateTime.now().millisecondsSinceEpoch}.mp4';
```

---

## 7. Academic supplement (for reports & reviewers)

Use this section in **project reports**, **README supplements**, or **demo grading**. Adjust wording to match your course’s honesty policy (e.g. “our team implemented…” vs “this submission implements…”).

### 7.1 Contribution vs vendor APIs (“who does the AI?”)

The **face replacement model and inference** run on **Segmind’s servers**. This repository does **not** train a neural network or host weights locally for swap. The **student / team contribution** is the **mobile application**: wiring inputs, uploads, API calls, response handling, UX, local storage, optional FFmpeg export, and error messaging.

| Responsibility | Provided by (vendor / library) | Implemented in this project (examples) |
|------------------|--------------------------------|----------------------------------------|
| Face-swap deep learning & inference | **Segmind** remote API | Calling `POST …/videofaceswap`, headers, JSON payload, parsing varied response formats (`segmind_video_face_swap_service.dart`) |
| Temporary public URLs for media | **Litterbox** (Catbox) | Multipart upload, progress callbacks (`temporary_image_host.dart`) |
| Video decoding / playback UI primitives | **Flutter** + **`video_player`** | `GeneratedVideoPage`, preview on Create |
| Trim UI / timeline | **`video_trimmer`** package | `VideoEditorPage` integration |
| Re-encode / filters | **FFmpeg** via **`ffmpeg_kit_flutter_new`** | Argument building, presets (`ffmpeg_video_export.dart`) |
| Save to Photos | **`gal`** | `save_exported_video.dart` |
| Overall UX, navigation, theme | — | `main.dart`, `app_theme.dart`, widgets |
| History of API attempts on device | — | JSON persistence in app documents |
| User-readable errors | — | `api_user_messages.dart` mapping HTTP/body to strings |

**One-line summary you can paste in a report:** *We built a Flutter client that orchestrates third-party hosting and Segmind’s Video Face Swap API; the AI swap itself is performed by Segmind, not reimplemented locally.*

---

### 7.2 Limitations and risks

| Category | Limitation / risk | Implication |
|----------|-------------------|-------------|
| **Network** | Face swap and uploads require internet | No offline swap; latency and failures depend on connectivity |
| **Billing / quotas** | Segmind uses API keys and account credits | 401/403/406/429-style failures possible; behavior documented in `api_user_messages.dart` |
| **Privacy of uploads** | Litterbox URLs are **world-readable** for their retention window | Do not upload confidential media; retention default `24h` (configurable in code) |
| **Processing bounds** | Segmind may impose length/resolution/credit limits | Very long or heavy videos may fail or cost more; see Segmind’s current model docs |
| **Platform** | FFmpeg export path disabled on web and some desktops | Demo “Studio export” on **Android / iOS / macOS** per `ffmpeg_video_export.dart` guards |
| **Legal / ethical** | Face swap can impersonate or harm | Use only with **consent** and lawful purpose; markers may ask for an ethics paragraph |
| **API drift** | Vendor may deprecate or change endpoints/models | Endpoint in code: `https://api.segmind.com/v1/videofaceswap` — verify against current Segmind docs before demo |

---

### 7.3 Testing and demo criteria

#### Automated check (smoke)

From the project root:

```bash
flutter pub get
flutter analyze lib test
flutter test
```

`test/widget_test.dart` checks that the **Create** screen loads (e.g. “Source video”, **Choose video**). It does **not** call Segmind or Litterbox (no integration tests with live APIs in-repo).

#### Manual test checklist (recommended for demos / grading)

Use **your own** API key and **short** test clips to save time and credits.

| # | Action | Expected result |
|---|--------|-----------------|
| 1 | Cold start app | **Create** screen appears; no crash |
| 2 | **Choose video** → pick a short MP4 | Preview plays; upload completes; “Public URL (ready)” or equivalent for video |
| 3 | **Choose image** → pick a clear face photo | Thumbnail shows; upload completes; URL ready |
| 4 | **Face swap** | Progress/busy state; then navigates to **Your video** with playable output |
| 5 | Playback | Play/pause, scrub, speed change works without crash |
| 6 | **Response history** (⋮ menu) | After a successful run, entry appears; tap replays if file still exists |
| 7 | **Edit** from player | **Studio** opens; trimmer shows timeline |
| 8 | **Export** (optional) | On supported OS: snackbar indicates save/path; on FFmpeg-missing platform: trim-only fallback or message per code path |
| 9 | Error path | Wrong/expired API key → user-visible error on **Create**, not a silent crash |
| 10 | Permissions | Deny gallery permission → picker or OS message explains; app remains stable |

**Demo tips:** Use airplane-mode once to show graceful upload/API failure; mention credits if the professor asks why the demo is short.

---

### 7.4 References (for citations)

Use the style your professor requires (IEEE, APA, etc.). Below are **stable entry points** you can cite or footnote.

**Framework & language**

- Flutter documentation: https://docs.flutter.dev/
- Dart language: https://dart.dev/

**Face swap API (project integration)**

- Segmind Video Faceswap API (parameters & usage — verify against current page): https://www.segmind.com/models/videofaceswap/api  
- HTTP endpoint used in code: `POST https://api.segmind.com/v1/videofaceswap` (`lib/services/segmind_video_face_swap_service.dart`)

**Temporary file hosting**

- Litterbox (Catbox file hosting — terms & retention): https://litterbox.catbox.moe/

**Key Flutter packages** (versions in `pubspec.yaml`)

- `http`: https://pub.dev/packages/http  
- `image_picker`: https://pub.dev/packages/image_picker  
- `video_player`: https://pub.dev/packages/video_player  
- `video_trimmer`: https://pub.dev/packages/video_trimmer  
- `ffmpeg_kit_flutter_new`: https://pub.dev/packages/ffmpeg_kit_flutter_new  
- `gal`: https://pub.dev/packages/gal  
- `path_provider`: https://pub.dev/packages/path_provider  

**Optional bibtex-style note:** If you need a minimal citation line: *Segmind, “Video Faceswap API Documentation,” Segmind [Online]. Available: `https://www.segmind.com/models/videofaceswap/api`.*

---

## Maintaining this document

When you add screens, routes, or change public service APIs, update **§3 Repository map**, **§4 Module reference**, **§5–6**, and any **§7** tables or references that become inaccurate.
