import 'package:flutter/material.dart';

import 'services/ffmpeg_video_export.dart';

/// GPU-side preview (Flutter [ColorFilter.matrix]) — close to FFmpeg export, not
/// pixel-identical. Export still uses libavfilter in [FFmpegVideoExport].
ColorFilter? videoLookPreviewColorFilter(VideoLookPreset preset) {
  final matrix = _matrixForPreset(preset);
  if (matrix == null) return null;
  return ColorFilter.matrix(matrix);
}

List<double>? _matrixForPreset(VideoLookPreset preset) {
  switch (preset) {
    case VideoLookPreset.original:
      return null;
    case VideoLookPreset.vivid:
      return _vividMatrix;
    case VideoLookPreset.monochrome:
      return _grayscaleMatrix;
    case VideoLookPreset.warm:
      return _warmMatrix;
    case VideoLookPreset.cool:
      return _coolMatrix;
  }
}

/// Wraps [child] (e.g. [VideoViewer]) so the selected look is visible while scrubbing.
Widget wrapVideoLookPreview({
  required Widget child,
  required VideoLookPreset preset,
  double intensity = 1.0,
}) {
  final base = _matrixForPreset(preset);
  final t = intensity.clamp(0.0, 1.0);
  if (base == null || t <= 0) return child;
  final m = _lerpFromIdentity(base, t);
  return ColorFiltered(colorFilter: ColorFilter.matrix(m), child: child);
}

/// Split compare preview: left side is original, right side has look applied.
Widget buildSplitLookPreview({
  required Widget originalChild,
  required Widget lookedChild,
  required double split,
}) {
  final s = split.clamp(0.0, 1.0);
  return Stack(
    fit: StackFit.expand,
    children: [
      originalChild,
      Align(
        alignment: Alignment.centerLeft,
        child: ClipRect(
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: s,
            child: lookedChild,
          ),
        ),
      ),
    ],
  );
}

List<double> _lerpFromIdentity(List<double> target, double t) {
  const id = [
    1.0, 0.0, 0.0, 0.0, 0.0,
    0.0, 1.0, 0.0, 0.0, 0.0,
    0.0, 0.0, 1.0, 0.0, 0.0,
    0.0, 0.0, 0.0, 1.0, 0.0,
  ];
  return List<double>.generate(
    target.length,
    (i) => id[i] + (target[i] - id[i]) * t,
  );
}

/// BT.709 luma → grayscale
const List<double> _grayscaleMatrix = [
  0.2126, 0, 0.0722, 0, 0,
  0.2126, 0, 0.0722, 0, 0,
  0.2126, 0, 0.0722, 0, 0,
  0, 0, 0, 1, 0,
];

/// Saturation boost + slight lift (matches “vivid” intent)
final List<double> _vividMatrix = () {
  final m = _saturationMatrix(1.28);
  m[4] += 0.035;
  m[9] += 0.035;
  m[14] += 0.035;
  return m;
}();

List<double> _saturationMatrix(double s) {
  const lr = 0.2126;
  const lg = 0.7152;
  const lb = 0.0722;
  final inv = 1.0 - s;
  return [
    inv * lr + s, inv * lg, inv * lb, 0, 0,
    inv * lr, inv * lg + s, inv * lb, 0, 0,
    inv * lr, inv * lg, inv * lb + s, 0, 0,
    0, 0, 0, 1, 0,
  ];
}

/// Slight warm push (R up, B down)
const List<double> _warmMatrix = [
  1.08, 0, 0, 0, 0.02,
  0, 1.05, 0, 0, 0,
  0, 0, 0.92, 0, 0,
  0, 0, 0, 1, 0,
];

/// Slight cool push (B up, R down)
const List<double> _coolMatrix = [
  0.94, 0, 0, 0, 0,
  0, 1.03, 0, 0, 0,
  0, 0, 1.06, 0, 0,
  0, 0, 0, 1, 0,
];
