import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'package:video_trimmer/video_trimmer.dart';

import 'app_theme.dart';
import 'services/ffmpeg_video_export.dart';
import 'services/save_exported_video.dart';
import 'video_look_preview.dart';

/// Trim + optional FFmpeg look presets; preview via [video_trimmer], export via FFmpeg.
///
/// [TrimViewer] must be in the tree **before** [Trimmer.loadVideo] completes,
/// or the broadcast [TrimmerEvent.initialized] is missed and the trimmer UI
/// stays empty (package behavior).
class VideoEditorPage extends StatefulWidget {
  const VideoEditorPage({super.key, required this.videoFile});

  final File videoFile;

  @override
  State<VideoEditorPage> createState() => _VideoEditorPageState();
}

class _VideoEditorPageState extends State<VideoEditorPage> {
  final Trimmer _trimmer = Trimmer();

  double _startValue = 0;
  double _endValue = 0;
  bool _isPlaying = false;
  bool _loading = true;
  bool _loadFailed = false;
  bool _saving = false;

  VideoLookPreset _look = VideoLookPreset.original;
  double _lookIntensity = 1.0;
  bool _compareMode = false;
  double _compareSplit = 0.5;
  ExportAspectPreset _aspectPreset = ExportAspectPreset.original;

  /// Max trim segment length. Must be small enough vs total duration so the
  /// package can use a scrollable filmstrip (`trimArea <= total`, see TrimViewer).
  Duration _maxTrimSegment = const Duration(seconds: 5);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_load());
    });
  }

  Future<void> _load() async {
    try {
      await _trimmer.loadVideo(videoFile: widget.videoFile);
      final c = _trimmer.videoPlayerController;
      if (c != null && c.value.isInitialized && mounted) {
        c.addListener(() {
          if (mounted) setState(() {});
        });
        final total = c.value.duration;
        _maxTrimSegment = _computeMaxTrimSegment(total);
        setState(() {
          _loading = false;
          _loadFailed = false;
          _endValue = total.inMilliseconds.toDouble();
        });
      } else if (mounted) {
        setState(() {
          _loading = false;
          _loadFailed = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadFailed = true;
        });
      }
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final dir = await getTemporaryDirectory();
      final out = File(
        '${dir.path}/studio_export_${DateTime.now().millisecondsSinceEpoch}.mp4',
      );
      final result = await FFmpegVideoExport.exportSegment(
        inputFile: widget.videoFile,
        outputFile: out,
        startMs: _startValue,
        endMs: _endValue,
        look: _look,
        lookIntensity: _lookIntensity,
        aspectPreset: _aspectPreset,
      );
      if (!mounted) return;

      if (result.ok && result.outputPath != null) {
        final summary = await saveExportedVideoToGalleryAndDownloads(
          result.outputPath!,
        );
        if (!mounted) return;
        setState(() => _saving = false);
        _showExportSnackBar(context, summary);
        return;
      }

      if (result.pluginMissing) {
        await _exportTrimOnlyWithTrimmer(
          note: (_look != VideoLookPreset.original && _lookIntensity > 0) ||
                  _aspectPreset != ExportAspectPreset.original
              ? 'Some export effects were not applied (needs FFmpeg). '
              : '',
        );
        return;
      }

      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Export failed\n${result.message ?? ''}',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Export error: $e')),
      );
    }
  }

  Future<void> _onTrimExportSaved({
    required String? path,
    required String note,
    required Completer<void> done,
  }) async {
    try {
      if (path == null) {
        if (mounted) {
          setState(() => _saving = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Export failed')),
          );
        }
        return;
      }
      final summary = await saveExportedVideoToGalleryAndDownloads(path);
      if (!mounted) return;
      setState(() => _saving = false);
      _showExportSnackBar(context, summary, prefix: note);
    } finally {
      if (!done.isCompleted) done.complete();
    }
  }

  void _showExportSnackBar(
    BuildContext context,
    ExportedVideoSaveSummary summary, {
    String prefix = '',
  }) {
    final messenger = ScaffoldMessenger.of(context);
    final copyPath = summary.copyPathForClipboard;
    final canOpenGallery = summary.savedToGallery && !kIsWeb;

    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 5),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              prefix.isEmpty
                  ? summary.shortMessage
                  : '$prefix${summary.shortMessage}',
            ),
            if (canOpenGallery || copyPath != null) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                runSpacing: 0,
                children: [
                  if (canOpenGallery)
                    TextButton(
                      onPressed: () {
                        messenger.hideCurrentSnackBar();
                        unawaited(Gal.open());
                      },
                      child: const Text('Open Photos'),
                    ),
                  if (copyPath != null)
                    TextButton(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: copyPath));
                        messenger.hideCurrentSnackBar();
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text('Path copied to clipboard'),
                          ),
                        );
                      },
                      child: const Text('Copy path'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// When FFmpeg native code is missing, export trim only via [video_trimmer].
  Future<void> _exportTrimOnlyWithTrimmer({required String note}) async {
    final done = Completer<void>();
    try {
      await _trimmer.saveTrimmedVideo(
        startValue: _startValue,
        endValue: _endValue,
        onSave: (path) {
          unawaited(_onTrimExportSaved(path: path, note: note, done: done));
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export error: $e')),
        );
      }
      if (!done.isCompleted) done.complete();
    }
    return done.future;
  }

  Widget _buildPreviewCanvas() {
    Widget player() => ColoredBox(
          color: Colors.black,
          child: VideoViewer(trimmer: _trimmer),
        );

    if (_compareMode) {
      return buildSplitLookPreview(
        split: _compareSplit,
        originalChild: player(),
        lookedChild: wrapVideoLookPreview(
          preset: _look,
          intensity: _lookIntensity,
          child: player(),
        ),
      );
    }
    return wrapVideoLookPreview(
      preset: _look,
      intensity: _lookIntensity,
      child: player(),
    );
  }

  @override
  void dispose() {
    try {
      _trimmer.dispose();
    } catch (_) {}
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final ready = !_loading &&
        !_loadFailed &&
        _trimmer.videoPlayerController?.value.isInitialized == true;
    final w = MediaQuery.sizeOf(context).width;

    return Container(
      decoration: AppTheme.scaffoldGradientBackground(),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Studio',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                'Trim, look & FFmpeg export',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurface.withValues(alpha: 0.5),
                ),
              ),
            ],
          ),
          actions: [
            if (ready)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: scheme.onPrimary,
                          ),
                        )
                      : const Icon(Icons.save_rounded, size: 20),
                  label: const Text('Export'),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ),
          ],
        ),
        body: Stack(
          fit: StackFit.expand,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _buildPreviewCanvas(),
                          if (_compareMode)
                            IgnorePointer(
                              child: Align(
                                alignment: Alignment(
                                  _compareSplit * 2 - 1,
                                  0,
                                ),
                                child: Container(
                                  width: 2,
                                  margin: const EdgeInsets.symmetric(vertical: 8),
                                  color: Colors.white.withValues(alpha: 0.9),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 12),
                  padding:
                      const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceElevated.withValues(alpha: 0.95),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: SizedBox(
                    height: 132,
                    child: TrimViewer(
                      trimmer: _trimmer,
                      type: ViewerType.auto,
                      viewerHeight: 56,
                      viewerWidth: w - 40,
                      maxVideoLength: _maxTrimSegment,
                      paddingFraction: 0.2,
                      durationTextStyle: TextStyle(
                        color: scheme.onSurface.withValues(alpha: 0.9),
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                      onChangeStart: (v) {
                        _startValue = v;
                      },
                      onChangeEnd: (v) {
                        _endValue = v;
                      },
                      onChangePlaybackState: (v) {
                        setState(() => _isPlaying = v);
                      },
                    ),
                  ),
                ),
                if (ready) ...[
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Look',
                          style: textTheme.labelLarge?.copyWith(
                            color: scheme.onSurface.withValues(alpha: 0.75),
                          ),
                        ),
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final preset in VideoLookPreset.values)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    label: Text(preset.title),
                                    selected: _look == preset,
                                    onSelected: (selected) {
                                      if (selected) {
                                        setState(() => _look = preset);
                                      }
                                    },
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Text(
                              'Intensity',
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSurface.withValues(alpha: 0.7),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${(_lookIntensity * 100).round()}%',
                              style: textTheme.bodySmall?.copyWith(
                                color: AppTheme.mint,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                        Slider(
                          value: _lookIntensity,
                          min: 0,
                          max: 1,
                          divisions: 20,
                          onChanged: (v) {
                            setState(() => _lookIntensity = v);
                          },
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Switch(
                              value: _compareMode,
                              onChanged: (v) {
                                setState(() => _compareMode = v);
                              },
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Split compare (Before / After)',
                              style: textTheme.bodyMedium,
                            ),
                          ],
                        ),
                        if (_compareMode)
                          Slider(
                            value: _compareSplit,
                            min: 0.05,
                            max: 0.95,
                            onChanged: (v) {
                              setState(() => _compareSplit = v);
                            },
                          ),
                        const SizedBox(height: 8),
                        Text(
                          'Export format',
                          style: textTheme.labelLarge?.copyWith(
                            color: scheme.onSurface.withValues(alpha: 0.75),
                          ),
                        ),
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final preset in ExportAspectPreset.values)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    label: Text(preset.title),
                                    selected: _aspectPreset == preset,
                                    onSelected: (selected) {
                                      if (selected) {
                                        setState(() => _aspectPreset = preset);
                                      }
                                    },
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Preview updates live. Split compare helps tune look before export.',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurface.withValues(alpha: 0.45),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (ready)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 52,
                          child: Text(
                            _formatDuration(
                              _trimmer.videoPlayerController!.value.position,
                            ),
                            style: TextStyle(
                              color: AppTheme.mint,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        Expanded(
                          child: VideoProgressIndicator(
                            _trimmer.videoPlayerController!,
                            allowScrubbing: true,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            colors: VideoProgressColors(
                              playedColor: scheme.primary,
                              bufferedColor:
                                  scheme.primary.withValues(alpha: 0.35),
                              backgroundColor: Colors.white12,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 52,
                          child: Text(
                            _formatDuration(
                              _trimmer.videoPlayerController!.value.duration,
                            ),
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              color: scheme.onSurface.withValues(alpha: 0.45),
                              fontSize: 12,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    8,
                    20,
                    12 + MediaQuery.paddingOf(context).bottom,
                  ),
                  child: Center(
                    child: FilledButton.tonal(
                      onPressed: ready
                          ? () async {
                              final playing =
                                  await _trimmer.videoPlaybackControl(
                                startValue: _startValue,
                                endValue: _endValue,
                              );
                              if (mounted) {
                                setState(() => _isPlaying = playing);
                              }
                            }
                          : null,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 32,
                          vertical: 16,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 28,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            _isPlaying ? 'Pause' : 'Preview selection',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (_loading)
              ColoredBox(
                color: Colors.black.withValues(alpha: 0.78),
                child: Center(
                  child: Card(
                    color: AppTheme.surfaceElevated,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 36,
                        vertical: 28,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 40,
                            height: 40,
                            child: CircularProgressIndicator(
                              strokeWidth: 3,
                              color: scheme.primary,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            'Preparing timeline…',
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Building thumbnails',
                            style: textTheme.bodySmall?.copyWith(
                              color:
                                  scheme.onSurface.withValues(alpha: 0.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (!_loading && _loadFailed)
              ColoredBox(
                color: Colors.black.withValues(alpha: 0.78),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Card(
                      color: AppTheme.surfaceElevated,
                      child: Padding(
                        padding: const EdgeInsets.all(22),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.error_outline_rounded,
                                size: 44, color: scheme.error),
                            const SizedBox(height: 14),
                            Text(
                              'Could not load this file for editing.',
                              textAlign: TextAlign.center,
                              style: textTheme.titleSmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String _formatDuration(Duration d) {
  final totalSeconds = d.inSeconds.clamp(0, 1 << 30);
  final h = totalSeconds ~/ 3600;
  final m = (totalSeconds % 3600) ~/ 60;
  final s = totalSeconds % 60;
  if (h > 0) {
    return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
  return '${m.toString()}:${s.toString().padLeft(2, '0')}';
}

Duration _computeMaxTrimSegment(Duration total) {
  final t = total.inMilliseconds;
  if (t <= 0) return const Duration(seconds: 3);
  final maxMs = (t / 1.42).floor();
  final clamped = maxMs.clamp(200, t);
  return Duration(milliseconds: clamped);
}
