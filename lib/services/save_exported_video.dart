import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';

/// Result of saving an exported file to gallery and/or Downloads (short UI copy).
class ExportedVideoSaveSummary {
  ExportedVideoSaveSummary({
    required this.savedToGallery,
    required this.savedToDownloads,
    this.downloadsFilePath,
    required this.sourceFilePath,
    this.galleryError,
    this.downloadsError,
  });

  final bool savedToGallery;
  final bool savedToDownloads;
  final String? downloadsFilePath;
  final String sourceFilePath;
  final String? galleryError;
  final String? downloadsError;

  /// One or two short lines for snackbars (no long paths).
  String get shortMessage {
    if (savedToGallery && savedToDownloads) {
      return 'Saved to Photos and Downloads';
    }
    if (savedToGallery) {
      return 'Saved to Photos';
    }
    if (savedToDownloads) {
      return 'Saved to Downloads';
    }
    final parts = <String>[];
    if (galleryError != null) parts.add(galleryError!);
    if (downloadsError != null) parts.add(downloadsError!);
    if (parts.isEmpty) {
      return 'Export saved';
    }
    return parts.join(' · ');
  }

  /// Best path for "Copy path" (prefers Downloads file; falls back to source).
  String? get copyPathForClipboard {
    if (downloadsFilePath != null) return downloadsFilePath;
    if (savedToGallery || savedToDownloads) return sourceFilePath;
    return sourceFilePath;
  }
}

/// Saves an exported video to the system gallery when supported, and copies to
/// the user Downloads folder when available.
Future<ExportedVideoSaveSummary> saveExportedVideoToGalleryAndDownloads(
  String videoPath,
) async {
  var savedToGallery = false;
  var savedToDownloads = false;
  String? downloadsPath;
  String? galleryErr;
  String? downloadsErr;

  if (!kIsWeb) {
    final tryGal = Platform.isIOS ||
        Platform.isAndroid ||
        Platform.isMacOS ||
        Platform.isWindows;
    if (tryGal) {
      try {
        final has = await Gal.hasAccess();
        final ok = has || await Gal.requestAccess();
        if (ok) {
          await Gal.putVideo(videoPath);
          savedToGallery = true;
        } else {
          galleryErr = 'Photos access denied';
        }
      } on GalException catch (e) {
        galleryErr = e.type.message;
      }
    }
  }

  try {
    final dd = await getDownloadsDirectory();
    if (dd != null) {
      if (!await dd.exists()) {
        await dd.create(recursive: true);
      }
      final name =
          'studio_export_${DateTime.now().millisecondsSinceEpoch}.mp4';
      final dest = File('${dd.path}/$name');
      await File(videoPath).copy(dest.path);
      savedToDownloads = true;
      downloadsPath = dest.path;
    }
  } catch (e) {
    downloadsErr = 'Downloads: $e';
  }

  return ExportedVideoSaveSummary(
    savedToGallery: savedToGallery,
    savedToDownloads: savedToDownloads,
    downloadsFilePath: downloadsPath,
    sourceFilePath: videoPath,
    galleryError: galleryErr,
    downloadsError: downloadsErr,
  );
}
