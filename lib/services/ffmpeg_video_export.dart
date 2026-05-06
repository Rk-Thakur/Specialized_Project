import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit_config.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

/// Color / tone presets applied at export time via FFmpeg [vf] filters.
enum VideoLookPreset {
  /// Trim only — fastest (stream copy, no re-encode).
  original,
  vivid,
  monochrome,
  warm,
  cool,
}

extension VideoLookPresetLabel on VideoLookPreset {
  String get title {
    switch (this) {
      case VideoLookPreset.original:
        return 'Original';
      case VideoLookPreset.vivid:
        return 'Vivid';
      case VideoLookPreset.monochrome:
        return 'B&W';
      case VideoLookPreset.warm:
        return 'Warm';
      case VideoLookPreset.cool:
        return 'Cool';
    }
  }
}

enum ExportAspectPreset {
  original,
  reel9x16,
  widescreen16x9,
  square1x1,
}

extension ExportAspectPresetLabel on ExportAspectPreset {
  String get title {
    switch (this) {
      case ExportAspectPreset.original:
        return 'Original';
      case ExportAspectPreset.reel9x16:
        return 'Reel 9:16';
      case ExportAspectPreset.widescreen16x9:
        return 'YouTube 16:9';
      case ExportAspectPreset.square1x1:
        return 'Square 1:1';
    }
  }
}

String? _aspectVfFor(ExportAspectPreset preset) {
  switch (preset) {
    case ExportAspectPreset.original:
      return null;
    case ExportAspectPreset.reel9x16:
      return 'scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920';
    case ExportAspectPreset.widescreen16x9:
      return 'scale=1920:1080:force_original_aspect_ratio=increase,crop=1920:1080';
    case ExportAspectPreset.square1x1:
      return 'scale=1080:1080:force_original_aspect_ratio=increase,crop=1080:1080';
  }
}

double _mix(double from, double to, double t) => from + (to - from) * t;

/// Builds FFmpeg `-vf` chains (subset of libavfilter; depends on FFmpeg build).
String? _vfFor(VideoLookPreset look, double intensity) {
  final t = intensity.clamp(0.0, 1.0);
  if (t <= 0) return null;
  switch (look) {
    case VideoLookPreset.original:
      return null;
    case VideoLookPreset.vivid:
      return 'eq=contrast=${_mix(1.0, 1.15, t)}:'
          'saturation=${_mix(1.0, 1.2, t)}:'
          'brightness=${_mix(0.0, 0.02, t)}';
    case VideoLookPreset.monochrome:
      return 'hue=s=${_mix(1.0, 0.0, t)}';
    case VideoLookPreset.warm:
      return 'eq=contrast=${_mix(1.0, 1.06, t)}:'
          'saturation=${_mix(1.0, 1.12, t)}:'
          'brightness=${_mix(0.0, 0.04, t)}';
    case VideoLookPreset.cool:
      return 'eq=contrast=${_mix(1.0, 1.05, t)}:'
          'saturation=${_mix(1.0, 0.9, t)}:'
          'brightness=${_mix(0.0, 0.02, t)}';
  }
}

class FFmpegExportResult {
  FFmpegExportResult._({
    required this.ok,
    this.outputPath,
    this.message,
    this.pluginMissing = false,
  });

  factory FFmpegExportResult.success(String path) {
    return FFmpegExportResult._(ok: true, outputPath: path);
  }

  factory FFmpegExportResult.failure(String message) {
    return FFmpegExportResult._(ok: false, message: message);
  }

  /// Native FFmpeg plugin not linked (wrong platform, minSdk, or hot-reload).
  factory FFmpegExportResult.pluginMissing(String message) {
    return FFmpegExportResult._(
      ok: false,
      message: message,
      pluginMissing: true,
    );
  }

  final bool ok;
  final String? outputPath;
  final String? message;

  /// When true, caller can fall back to [video_trimmer] export (trim only).
  final bool pluginMissing;
}

/// Exports a time range from [inputFile] using FFmpeg (trim + optional filters).
class FFmpegVideoExport {
  FFmpegVideoExport._();

  static Future<FFmpegExportResult> exportSegment({
    required File inputFile,
    required File outputFile,
    required double startMs,
    required double endMs,
    required VideoLookPreset look,
    double lookIntensity = 1.0,
    ExportAspectPreset aspectPreset = ExportAspectPreset.original,
  }) async {
    if (kIsWeb) {
      return FFmpegExportResult.pluginMissing(
        'FFmpeg is not available on web.',
      );
    }
    if (Platform.isWindows || Platform.isLinux) {
      return FFmpegExportResult.pluginMissing(
        'FFmpeg Kit is not supported on this desktop OS (use iOS, Android, or macOS).',
      );
    }

    if (!await inputFile.exists()) {
      return FFmpegExportResult.failure('Input file missing');
    }
    final durationMs = endMs - startMs;
    if (durationMs <= 0) {
      return FFmpegExportResult.failure('Invalid trim range');
    }
    final startSec = startMs / 1000.0;
    final durationSec = durationMs / 1000.0;

    if (outputFile.existsSync()) {
      await outputFile.delete();
    }

    final lookVf = _vfFor(look, lookIntensity);
    final aspectVf = _aspectVfFor(aspectPreset);
    final vfParts = <String>[
      if (aspectVf != null) aspectVf,
      if (lookVf != null) lookVf,
    ];
    final vf = vfParts.isEmpty ? null : vfParts.join(',');
    final args = <String>[
      '-y',
      '-ss',
      startSec.toString(),
      '-i',
      inputFile.path,
      '-t',
      durationSec.toString(),
    ];

    if (vf == null) {
      args.addAll(['-c', 'copy']);
    } else {
      args.addAll([
        '-vf',
        vf,
        '-c:v',
        'libx264',
        '-preset',
        'fast',
        '-crf',
        '23',
        '-c:a',
        'aac',
        '-b:a',
        '128k',
      ]);
    }
    args.add(outputFile.path);

    try {
      await FFmpegKitConfig.init();
      final session = await FFmpegKit.executeWithArguments(args);
      final code = await session.getReturnCode();
      if (ReturnCode.isSuccess(code)) {
        if (!await outputFile.exists()) {
          return FFmpegExportResult.failure('Output file was not created');
        }
        return FFmpegExportResult.success(outputFile.path);
      }
      final logs = await session.getLogsAsString();
      final tail =
          logs.length > 600 ? '${logs.substring(logs.length - 600)}…' : logs;
      return FFmpegExportResult.failure(
        tail.isEmpty ? 'FFmpeg failed (code: ${code?.getValue()})' : tail,
      );
    } on MissingPluginException catch (e) {
      return FFmpegExportResult.pluginMissing(
        'FFmpeg native plugin not loaded.\n'
        '• Stop the app and run a full rebuild (not hot reload).\n'
        '• Android: minSdk must be 24+ (project is set accordingly).\n'
        '• iOS: run `cd ios && pod install`.\n'
        '${e.message}',
      );
    } on PlatformException catch (e) {
      return FFmpegExportResult.pluginMissing(
        'FFmpeg platform error: ${e.message}',
      );
    }
  }
}
