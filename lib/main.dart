import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

import 'app_theme.dart';
import 'generated_video_page.dart';
import 'services/api_user_messages.dart';
import 'services/segmind_video_face_swap_service.dart';
import 'widgets/shimmer_sweep.dart';
import 'services/temporary_image_host.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Video generation',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      themeMode: ThemeMode.dark,
      home: const FaceSwapCreatePage(),
    );
  }
}

class FaceSwapCreatePage extends StatefulWidget {
  const FaceSwapCreatePage({super.key});

  @override
  State<FaceSwapCreatePage> createState() => _FaceSwapCreatePageState();
}

class _FaceSwapCreatePageState extends State<FaceSwapCreatePage>
    with TickerProviderStateMixin {
  final _picker = ImagePicker();
  final SegmindVideoFaceSwapService _segmind = SegmindVideoFaceSwapService();

  XFile? _pickedVideo;
  VideoPlayerController? _videoPreviewController;
  String? _videoPublicUrl;
  bool _videoUploading = false;
  String? _videoUploadError;

  XFile? _pickedImage;
  String? _imagePublicUrl;
  bool _imageUploading = false;
  String? _imageUploadError;

  /// 0–1 while uploading to Litterbox; `null` when idle.
  double? _videoUploadProgress;
  double? _imageUploadProgress;

  String? _errorText;
  bool _busy = false;

  late final AnimationController _pageEnter;

  @override
  void initState() {
    super.initState();
    unawaited(_segmind.loadResponseHistory());
    _pageEnter = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..forward();
  }

  @override
  void dispose() {
    _segmind.dispose();
    _pageEnter.dispose();
    _videoPreviewController?.dispose();
    super.dispose();
  }

  Widget _stagger(Widget child, double begin, double end) {
    final anim = CurvedAnimation(
      parent: _pageEnter,
      curve: Interval(begin, end, curve: Curves.easeOutCubic),
    );
    return FadeTransition(
      opacity: anim,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.06),
          end: Offset.zero,
        ).animate(anim),
        child: child,
      ),
    );
  }

  bool get _videoReady =>
      _pickedVideo != null &&
      !_videoUploading &&
      _videoPublicUrl != null &&
      _videoPublicUrl!.isNotEmpty;

  bool get _imageReady =>
      _pickedImage != null &&
      !_imageUploading &&
      _imagePublicUrl != null &&
      _imagePublicUrl!.isNotEmpty;

  bool get _canFaceSwap => _imageReady && _videoReady;

  Future<void> _pickVideoFromGallery() async {
    if (_busy) return;
    final x = await _picker.pickVideo(source: ImageSource.gallery);
    if (x == null || !mounted) return;

    await _videoPreviewController?.dispose();
    _videoPreviewController = null;

    setState(() {
      _pickedVideo = x;
      _videoPublicUrl = null;
      _videoUploadError = null;
      _videoUploading = true;
      _videoUploadProgress = 0;
      _errorText = null;
    });

    Future<void> uploadJob() async {
      try {
        final url = await uploadXFileToPublicUrl(
          x,
          onProgress: (sent, total) {
            if (!mounted || total <= 0) return;
            setState(() => _videoUploadProgress = sent / total);
          },
        );
        if (!mounted) return;
        setState(() {
          _videoPublicUrl = url;
          _videoUploading = false;
          _videoUploadProgress = null;
          _videoUploadError = null;
        });
      } on TemporaryImageHostException catch (e) {
        if (!mounted) return;
        setState(() {
          _videoUploading = false;
          _videoUploadProgress = null;
          _videoUploadError = userMessageForUpload(e);
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _videoUploading = false;
          _videoUploadProgress = null;
          _videoUploadError = userMessageForUpload(e);
        });
      }
    }

    final uploadFuture = uploadJob();

    final ctrl = VideoPlayerController.file(File(x.path));
    try {
      await ctrl.initialize();
      if (!mounted) {
        await ctrl.dispose();
        await uploadFuture;
        return;
      }
      _videoPreviewController = ctrl;
      await ctrl.setLooping(true);
      await ctrl.play();
      setState(() {});
    } catch (e) {
      await ctrl.dispose();
      if (mounted) {
        setState(() => _errorText = 'Could not preview video: $e');
      }
    }

    await uploadFuture;
  }

  Future<void> _pickImageFromGallery() async {
    if (_busy) return;
    final x = await _picker.pickImage(source: ImageSource.gallery);
    if (x == null || !mounted) return;

    setState(() {
      _pickedImage = x;
      _imagePublicUrl = null;
      _imageUploadError = null;
      _imageUploading = true;
      _imageUploadProgress = 0;
      _errorText = null;
    });

    try {
      final url = await uploadXFileToPublicUrl(
        x,
        onProgress: (sent, total) {
          if (!mounted || total <= 0) return;
          setState(() => _imageUploadProgress = sent / total);
        },
      );
      if (!mounted) return;
      setState(() {
        _imagePublicUrl = url;
        _imageUploading = false;
        _imageUploadProgress = null;
        _imageUploadError = null;
      });
    } on TemporaryImageHostException catch (e) {
      if (!mounted) return;
      setState(() {
        _imageUploading = false;
        _imageUploadProgress = null;
        _imageUploadError = userMessageForUpload(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _imageUploading = false;
        _imageUploadProgress = null;
        _imageUploadError = userMessageForUpload(e);
      });
    }
  }

  Future<void> _retryVideoUpload() async {
    final v = _pickedVideo;
    if (v == null || _busy) return;
    setState(() {
      _videoUploading = true;
      _videoUploadError = null;
      _videoPublicUrl = null;
      _videoUploadProgress = 0;
    });
    try {
      final url = await uploadXFileToPublicUrl(
        v,
        onProgress: (sent, total) {
          if (!mounted || total <= 0) return;
          setState(() => _videoUploadProgress = sent / total);
        },
      );
      if (!mounted) return;
      setState(() {
        _videoPublicUrl = url;
        _videoUploading = false;
        _videoUploadProgress = null;
      });
    } on TemporaryImageHostException catch (e) {
      if (!mounted) return;
      setState(() {
        _videoUploading = false;
        _videoUploadProgress = null;
        _videoUploadError = userMessageForUpload(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _videoUploading = false;
        _videoUploadProgress = null;
        _videoUploadError = userMessageForUpload(e);
      });
    }
  }

  Future<void> _retryImageUpload() async {
    final img = _pickedImage;
    if (img == null || _busy) return;
    setState(() {
      _imageUploading = true;
      _imageUploadError = null;
      _imagePublicUrl = null;
      _imageUploadProgress = 0;
    });
    try {
      final url = await uploadXFileToPublicUrl(
        img,
        onProgress: (sent, total) {
          if (!mounted || total <= 0) return;
          setState(() => _imageUploadProgress = sent / total);
        },
      );
      if (!mounted) return;
      setState(() {
        _imagePublicUrl = url;
        _imageUploading = false;
        _imageUploadProgress = null;
      });
    } on TemporaryImageHostException catch (e) {
      if (!mounted) return;
      setState(() {
        _imageUploading = false;
        _imageUploadProgress = null;
        _imageUploadError = userMessageForUpload(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _imageUploading = false;
        _imageUploadProgress = null;
        _imageUploadError = userMessageForUpload(e);
      });
    }
  }

  Future<void> _clearPickedVideo() async {
    final v = _videoPreviewController;
    _videoPreviewController = null;
    unawaited(v?.dispose() ?? Future.value());
    setState(() {
      _pickedVideo = null;
      _videoPublicUrl = null;
      _videoUploading = false;
      _videoUploadError = null;
    });
  }

  void _clearPickedImage() {
    if (_busy) return;
    setState(() {
      _pickedImage = null;
      _imagePublicUrl = null;
      _imageUploading = false;
      _imageUploadError = null;
    });
  }

  Widget? _buildSourcePreview(ColorScheme scheme) {
    final vc = _videoPreviewController;
    if (_pickedVideo != null &&
        vc != null &&
        vc.value.isInitialized) {
      return ColoredBox(
        key: ValueKey<String>('v_${_pickedVideo!.path}'),
        color: Colors.black,
        child: Center(
          child: FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: vc.value.size.width,
              height: vc.value.size.height,
              child: VideoPlayer(vc),
            ),
          ),
        ),
      );
    }
    return null;
  }

  Widget? _buildImagePreview(ColorScheme scheme) {
    final img = _pickedImage;
    if (img == null) return null;
    return ColoredBox(
      key: ValueKey<String>('i_${img.path}'),
      color: Colors.black,
      child: Center(
        child: Image.file(
          File(img.path),
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) {
            return Icon(
              Icons.broken_image_outlined,
              size: 48,
              color: scheme.outline,
            );
          },
        ),
      ),
    );
  }

  void _resetForm() {
    if (_busy) return;
    final v = _videoPreviewController;
    _videoPreviewController = null;
    unawaited(v?.dispose() ?? Future.value());
    setState(() {
      _pickedVideo = null;
      _videoPublicUrl = null;
      _videoUploading = false;
      _videoUploadError = null;
      _videoUploadProgress = null;
      _pickedImage = null;
      _imagePublicUrl = null;
      _imageUploading = false;
      _imageUploadError = null;
      _imageUploadProgress = null;
      _errorText = null;
    });
    HapticFeedback.selectionClick();
  }

  Future<void> _onFaceSwap() async {
    if (!_imageReady || !_videoReady) return;

    setState(() {
      _busy = true;
      _errorText = null;
    });

    try {
      final file = await _segmind.videoFaceSwapToTempFile(
        sourceImgUrl: _imagePublicUrl!,
        videoInputUrl: _videoPublicUrl!,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      HapticFeedback.lightImpact();
      await Navigator.of(context).push<void>(
        AppTheme.fadeSlideRoute<void>(
          GeneratedVideoPage.file(videoFile: file),
        ),
      );
    } on SegmindApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errorText = userMessageForSegmind(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errorText = userMessageForSegmind(e);
      });
    }
  }

  void _showSegmindPayloadDialog(
    BuildContext dialogContext,
    SegmindResponseRecord r,
  ) {
    final payload = const JsonEncoder.withIndent('  ').convert(r.requestPayload);
    final tail =
        payload.length > 1200 ? '${payload.substring(0, 1200)}…' : payload;
    showDialog<void>(
      context: dialogContext,
      builder: (dCtx) => AlertDialog(
        title: const Text('Request payload'),
        content: SingleChildScrollView(
          child: SelectableText(tail),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _showSegmindResponseHistory() async {
    await _segmind.loadResponseHistory();
    if (!mounted) return;

    final records = List<SegmindResponseRecord>.of(_segmind.responseHistory);
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (modalContext) {
        final scheme = Theme.of(modalContext).colorScheme;
        final textTheme = Theme.of(modalContext).textTheme;

        if (records.isEmpty) {
          return Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              8,
              24,
              24 + MediaQuery.paddingOf(modalContext).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Response history',
                  style: textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'No Segmind face-swap responses yet. After you run face '
                  'swap, each attempt is listed here (saved on this device).',
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurface.withValues(alpha: 0.65),
                  ),
                ),
              ],
            ),
          );
        }

        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.5,
          minChildSize: 0.28,
          maxChildSize: 0.92,
          builder: (dragContext, scrollController) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Response history',
                          style: textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Reload from disk',
                        onPressed: () async {
                          Navigator.of(modalContext).pop();
                          if (!mounted) return;
                          await _showSegmindResponseHistory();
                        },
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    '${records.length} saved ${records.length == 1 ? 'entry' : 'entries'}',
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurface.withValues(alpha: 0.55),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    controller: scrollController,
                    padding: EdgeInsets.fromLTRB(
                      16,
                      0,
                      16,
                      16 + MediaQuery.paddingOf(dragContext).bottom,
                    ),
                    itemCount: records.length,
                    itemBuilder: (_, index) {
                      final r = records[records.length - 1 - index];
                      final ok = r.statusCode >= 200 &&
                          r.statusCode < 300 &&
                          (r.outputFilePath?.isNotEmpty ?? false);
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          leading: Icon(
                            ok ? Icons.check_circle_outline : Icons.error_outline,
                            color: ok ? scheme.primary : scheme.error,
                          ),
                          title: Text(
                            r.requestedAt.toLocal().toString().split('.').first,
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              ok
                                  ? 'HTTP ${r.statusCode} · tap to play'
                                  : 'HTTP ${r.statusCode}${r.errorBodyPreview != null ? '\n${r.errorBodyPreview}' : ''}',
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSurface.withValues(alpha: 0.72),
                              ),
                            ),
                          ),
                          isThreeLine: !ok,
                          trailing: IconButton(
                            tooltip: 'Request details',
                            icon: const Icon(Icons.info_outline_rounded),
                            onPressed: () =>
                                _showSegmindPayloadDialog(modalContext, r),
                          ),
                          onTap: () async {
                            if (ok &&
                                r.outputFilePath != null &&
                                r.outputFilePath!.isNotEmpty) {
                              final file = File(r.outputFilePath!);
                              if (await file.exists()) {
                                if (!modalContext.mounted) return;
                                Navigator.of(modalContext).pop();
                                if (!mounted) return;
                                await Navigator.of(context).push<void>(
                                  AppTheme.fadeSlideRoute<void>(
                                    GeneratedVideoPage.file(videoFile: file),
                                  ),
                                );
                                return;
                              }
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Video file is missing (deleted or not on this device).',
                                    ),
                                  ),
                                );
                              }
                              return;
                            }
                            _showSegmindPayloadDialog(modalContext, r);
                          },
                        ),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      decoration: AppTheme.scaffoldGradientBackground(),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: CustomScrollView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            SliverAppBar.large(
              floating: true,
              stretch: true,
              actions: [
                PopupMenuButton<String>(
                  tooltip: 'More',
                  icon: Icon(
                    Icons.more_vert_rounded,
                    color: scheme.onSurface.withValues(alpha: 0.85),
                  ),
                  onSelected: (value) async {
                    if (value == 'history') {
                      await _showSegmindResponseHistory();
                      return;
                    }
                    if (value == 'reset') _resetForm();
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem<String>(
                      value: 'history',
                      child: Row(
                        children: [
                          Icon(
                            Icons.history_rounded,
                            size: 22,
                            color: scheme.onSurface.withValues(alpha: 0.9),
                          ),
                          const SizedBox(width: 12),
                          const Text('Response history'),
                        ],
                      ),
                    ),
                    PopupMenuItem<String>(
                      value: 'reset',
                      enabled: !_busy,
                      child: Row(
                        children: [
                          Icon(
                            Icons.restart_alt_rounded,
                            size: 22,
                            color: scheme.onSurface.withValues(alpha: 0.9),
                          ),
                          const SizedBox(width: 12),
                          const Text('Reset form'),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 4),
              ],
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Create',
                    style: textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                    ),
                  ),
                  Text(
                    'Segmind face swap',
                    style: textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurface.withValues(alpha: 0.55),
                    ),
                  ),
                ],
              ),
            ),
            SliverToBoxAdapter(
              child: AnimatedSize(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                child: _busy
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0, end: 1),
                          duration: const Duration(milliseconds: 400),
                          curve: Curves.easeOutCubic,
                          builder: (context, glow, child) {
                            return DecoratedBox(
                              decoration: BoxDecoration(
                                boxShadow: [
                                  BoxShadow(
                                    color: scheme.primary.withValues(
                                      alpha: 0.35 * glow,
                                    ),
                                    blurRadius: 12 * glow,
                                    spreadRadius: 0,
                                  ),
                                ],
                              ),
                              child: child,
                            );
                          },
                          child: LinearProgressIndicator(
                            minHeight: 4,
                            backgroundColor: scheme.surfaceContainerHighest
                                .withValues(alpha: 0.45),
                            color: scheme.primary,
                          ),
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  _stagger(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _SectionHeader(
                          icon: Icons.video_library_outlined,
                          title: 'Source video',
                          subtitle:
                              'Target video from gallery → public URL for face swap.',
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                    0.0,
                    0.24,
                  ),
                  _stagger(
                    DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.accent.withValues(alpha: 0.12),
                            blurRadius: 32,
                            spreadRadius: -6,
                            offset: const Offset(0, 16),
                          ),
                          BoxShadow(
                            color: AppTheme.mint.withValues(alpha: 0.07),
                            blurRadius: 40,
                            offset: const Offset(0, 20),
                          ),
                        ],
                      ),
                      child: Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                children: [
                                  FilledButton.tonalIcon(
                                    onPressed: _busy
                                        ? null
                                        : _pickVideoFromGallery,
                                    icon: const Icon(
                                      Icons.video_library_outlined,
                                    ),
                                    label: const Text('Choose video'),
                                  ),
                                  if (_pickedVideo != null)
                                    IconButton.filledTonal(
                                      tooltip: 'Clear',
                                      onPressed:
                                          _busy ? null : _clearPickedVideo,
                                      icon: const Icon(Icons.close_rounded),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(16),
                                child: AspectRatio(
                                  aspectRatio: 16 / 9,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      AnimatedSwitcher(
                                        duration: const Duration(
                                          milliseconds: 380,
                                        ),
                                        switchInCurve: Curves.easeOutCubic,
                                        switchOutCurve: Curves.easeInCubic,
                                        transitionBuilder:
                                            (child, animation) {
                                          return FadeTransition(
                                            opacity: animation,
                                            child: ScaleTransition(
                                              scale: Tween<double>(
                                                begin: 0.96,
                                                end: 1,
                                              ).animate(animation),
                                              child: child,
                                            ),
                                          );
                                        },
                                        child: _buildSourcePreview(scheme) ??
                                            Container(
                                              key: const ValueKey('empty'),
                                              alignment: Alignment.center,
                                              decoration: BoxDecoration(
                                                gradient: LinearGradient(
                                                  begin: Alignment.topLeft,
                                                  end: Alignment.bottomRight,
                                                  colors: [
                                                    scheme
                                                        .surfaceContainerHighest,
                                                    scheme.surfaceContainerLow,
                                                  ],
                                                ),
                                              ),
                                              child: _FloatingEmptyHint(
                                                scheme: scheme,
                                                textTheme: textTheme,
                                                icon: Icons.perm_media_outlined,
                                                label: 'No video yet',
                                              ),
                                            ),
                                      ),
                                      ShimmerSweep(
                                        active: _busy &&
                                            (_videoPreviewController?.value
                                                    .isInitialized ??
                                                false),
                                      ),
                                      if (_pickedVideo != null &&
                                          _videoPreviewController != null &&
                                          _videoPreviewController!
                                              .value.isInitialized)
                                        Positioned(
                                          right: 8,
                                          bottom: 8,
                                          child: ListenableBuilder(
                                            listenable:
                                                _videoPreviewController!,
                                            builder: (context, _) {
                                              final vc =
                                                  _videoPreviewController!;
                                              final muted =
                                                  vc.value.volume <= 0.001;
                                              return Material(
                                                color: scheme.surface
                                                    .withValues(alpha: 0.72),
                                                shape: const CircleBorder(),
                                                clipBehavior: Clip.antiAlias,
                                                child: IconButton(
                                                  tooltip: muted
                                                      ? 'Unmute'
                                                      : 'Mute',
                                                  onPressed: () async {
                                                    await vc.setVolume(
                                                      muted ? 1.0 : 0.0,
                                                    );
                                                  },
                                                  icon: Icon(
                                                    muted
                                                        ? Icons
                                                            .volume_off_rounded
                                                        : Icons
                                                            .volume_up_rounded,
                                                    color: scheme.onSurface,
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              if (_pickedVideo != null) ...[
                                const SizedBox(height: 12),
                                if (_videoUploading)
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      ClipRRect(
                                        borderRadius:
                                            BorderRadius.circular(2),
                                        child: LinearProgressIndicator(
                                          value: _videoUploadProgress,
                                          minHeight: 4,
                                          backgroundColor: scheme
                                              .surfaceContainerHighest
                                              .withValues(alpha: 0.5),
                                          color: scheme.primary,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        _videoUploadProgress != null
                                            ? 'Uploading video… ${(_videoUploadProgress! * 100).clamp(0, 100).toStringAsFixed(0)}%'
                                            : 'Uploading video to get a public URL…',
                                        style: textTheme.bodySmall?.copyWith(
                                          color: scheme.onSurface
                                              .withValues(alpha: 0.65),
                                        ),
                                      ),
                                    ],
                                  ),
                                if (_videoUploadError != null &&
                                    _videoUploadError!.isNotEmpty)
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text(
                                        _videoUploadError!,
                                        style: textTheme.bodySmall?.copyWith(
                                          color: scheme.error,
                                        ),
                                      ),
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: TextButton(
                                          onPressed: _busy
                                              ? null
                                              : _retryVideoUpload,
                                          child: const Text('Retry upload'),
                                        ),
                                      ),
                                    ],
                                  ),
                                if (_videoPublicUrl != null &&
                                    _videoPublicUrl!.isNotEmpty &&
                                    !_videoUploading)
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text(
                                        'Public URL (ready)',
                                        style: textTheme.labelLarge?.copyWith(
                                          color: scheme.primary,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      SelectableText(
                                        _videoPublicUrl!,
                                        style: textTheme.bodySmall?.copyWith(
                                          color: scheme.onSurface
                                              .withValues(alpha: 0.85),
                                          fontFamily: 'monospace',
                                        ),
                                      ),
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: TextButton.icon(
                                          onPressed: () {
                                            Clipboard.setData(
                                              ClipboardData(
                                                text: _videoPublicUrl!,
                                              ),
                                            );
                                            ScaffoldMessenger.of(
                                              context,
                                            ).showSnackBar(
                                              const SnackBar(
                                                content: Text('URL copied'),
                                              ),
                                            );
                                          },
                                          icon: const Icon(
                                            Icons.copy_rounded,
                                            size: 18,
                                          ),
                                          label: const Text('Copy URL'),
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    0.06,
                    0.42,
                  ),
                  _stagger(
                    const SizedBox(height: 22),
                    0.34,
                    0.5,
                  ),
                  _stagger(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _SectionHeader(
                          icon: Icons.image_outlined,
                          title: 'Source image',
                          subtitle:
                              'Face source image → public URL (required with video).',
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                    0.36,
                    0.52,
                  ),
                  _stagger(
                    DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.accent.withValues(alpha: 0.1),
                            blurRadius: 28,
                            spreadRadius: -6,
                            offset: const Offset(0, 14),
                          ),
                          BoxShadow(
                            color: AppTheme.mint.withValues(alpha: 0.06),
                            blurRadius: 36,
                            offset: const Offset(0, 18),
                          ),
                        ],
                      ),
                      child: Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                children: [
                                  FilledButton.tonalIcon(
                                    onPressed: _busy
                                        ? null
                                        : _pickImageFromGallery,
                                    icon: const Icon(Icons.image_outlined),
                                    label: const Text('Choose image'),
                                  ),
                                  if (_pickedImage != null)
                                    IconButton.filledTonal(
                                      tooltip: 'Clear',
                                      onPressed:
                                          _busy ? null : _clearPickedImage,
                                      icon: const Icon(Icons.close_rounded),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(16),
                                child: AspectRatio(
                                  aspectRatio: 16 / 9,
                                  child: AnimatedSwitcher(
                                    duration: const Duration(
                                      milliseconds: 380,
                                    ),
                                    switchInCurve: Curves.easeOutCubic,
                                    switchOutCurve: Curves.easeInCubic,
                                    transitionBuilder: (child, animation) {
                                      return FadeTransition(
                                        opacity: animation,
                                        child: ScaleTransition(
                                          scale: Tween<double>(
                                            begin: 0.96,
                                            end: 1,
                                          ).animate(animation),
                                          child: child,
                                        ),
                                      );
                                    },
                                    child: _buildImagePreview(scheme) ??
                                        Container(
                                          key: const ValueKey('img-empty'),
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                              colors: [
                                                scheme
                                                    .surfaceContainerHighest,
                                                scheme.surfaceContainerLow,
                                              ],
                                            ),
                                          ),
                                          child: _FloatingEmptyHint(
                                            scheme: scheme,
                                            textTheme: textTheme,
                                            icon: Icons.image_outlined,
                                            label: 'No image yet',
                                          ),
                                        ),
                                  ),
                                ),
                              ),
                              if (_pickedImage != null) ...[
                                const SizedBox(height: 12),
                                if (_imageUploading)
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      ClipRRect(
                                        borderRadius:
                                            BorderRadius.circular(2),
                                        child: LinearProgressIndicator(
                                          value: _imageUploadProgress,
                                          minHeight: 4,
                                          backgroundColor: scheme
                                              .surfaceContainerHighest
                                              .withValues(alpha: 0.5),
                                          color: scheme.primary,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        _imageUploadProgress != null
                                            ? 'Uploading image… ${(_imageUploadProgress! * 100).clamp(0, 100).toStringAsFixed(0)}%'
                                            : 'Uploading image to get a public URL…',
                                        style: textTheme.bodySmall?.copyWith(
                                          color: scheme.onSurface
                                              .withValues(alpha: 0.65),
                                        ),
                                      ),
                                    ],
                                  ),
                                if (_imageUploadError != null &&
                                    _imageUploadError!.isNotEmpty)
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text(
                                        _imageUploadError!,
                                        style: textTheme.bodySmall?.copyWith(
                                          color: scheme.error,
                                        ),
                                      ),
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: TextButton(
                                          onPressed: _busy
                                              ? null
                                              : _retryImageUpload,
                                          child: const Text('Retry upload'),
                                        ),
                                      ),
                                    ],
                                  ),
                                if (_imagePublicUrl != null &&
                                    _imagePublicUrl!.isNotEmpty &&
                                    !_imageUploading)
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text(
                                        'Public URL (ready)',
                                        style: textTheme.labelLarge?.copyWith(
                                          color: scheme.primary,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      SelectableText(
                                        _imagePublicUrl!,
                                        style: textTheme.bodySmall?.copyWith(
                                          color: scheme.onSurface
                                              .withValues(alpha: 0.85),
                                          fontFamily: 'monospace',
                                        ),
                                      ),
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: TextButton.icon(
                                          onPressed: () {
                                            Clipboard.setData(
                                              ClipboardData(
                                                text: _imagePublicUrl!,
                                              ),
                                            );
                                            ScaffoldMessenger.of(
                                              context,
                                            ).showSnackBar(
                                              const SnackBar(
                                                content: Text('URL copied'),
                                              ),
                                            );
                                          },
                                          icon: const Icon(
                                            Icons.copy_rounded,
                                            size: 18,
                                          ),
                                          label: const Text('Copy URL'),
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    0.38,
                    0.56,
                  ),
                  _stagger(
                    const SizedBox(height: 24),
                    0.14,
                    0.38,
                  ),
                  _stagger(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _AnimatedFaceSwapCta(
                          busy: _busy,
                          onPressed:
                              (_busy || !_canFaceSwap) ? null : _onFaceSwap,
                          scheme: scheme,
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            _canFaceSwap
                                ? 'Sends your public image + video URLs to Segmind; opens the result when ready.'
                                : 'Upload both a video and a face image to enable face swap.',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurface.withValues(alpha: 0.5),
                              height: 1.35,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    ),
                    0.18,
                    0.52,
                  ),
                  _stagger(
                    AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) {
                      return FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position:
                              Tween<Offset>(
                                begin: const Offset(0, 0.04),
                                end: Offset.zero,
                              ).animate(
                                CurvedAnimation(
                                  parent: animation,
                                  curve: Curves.easeOutCubic,
                                ),
                              ),
                          child: child,
                        ),
                      );
                    },
                    child: _errorText == null
                        ? const SizedBox.shrink(key: ValueKey('no-err'))
                        : Padding(
                            key: ValueKey(_errorText),
                            padding: const EdgeInsets.only(top: 20),
                            child: Card(
                              color: scheme.errorContainer.withValues(
                                alpha: 0.35,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      Icons.error_outline_rounded,
                                      color: scheme.error,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        _errorText!,
                                        style: textTheme.bodyMedium?.copyWith(
                                          color: scheme.onErrorContainer,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                    ),
                    0.26,
                    0.62,
                  ),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                scheme.primary.withValues(alpha: 0.2),
                scheme.secondary.withValues(alpha: 0.12),
              ],
            ),
            boxShadow: [
              BoxShadow(
                color: scheme.primary.withValues(alpha: 0.18),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.all(11),
            child: Icon(icon, color: scheme.primary, size: 22),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurface.withValues(alpha: 0.52),
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FloatingEmptyHint extends StatefulWidget {
  const _FloatingEmptyHint({
    required this.scheme,
    required this.textTheme,
    this.icon = Icons.perm_media_outlined,
    this.label = 'No source yet',
  });

  final ColorScheme scheme;
  final TextTheme textTheme;
  final IconData icon;
  final String label;

  @override
  State<_FloatingEmptyHint> createState() => _FloatingEmptyHintState();
}

class _FloatingEmptyHintState extends State<_FloatingEmptyHint>
    with SingleTickerProviderStateMixin {
  late final AnimationController _drift;

  @override
  void initState() {
    super.initState();
    _drift = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _drift,
      builder: (context, child) {
        final y = math.sin(_drift.value * math.pi * 2) * 5;
        return Transform.translate(
          offset: Offset(0, y),
          child: child,
        );
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            widget.icon,
            size: 44,
            color: widget.scheme.outline.withValues(alpha: 0.85),
          ),
          const SizedBox(height: 10),
          Text(
            widget.label,
            style: widget.textTheme.bodyMedium?.copyWith(
              color: widget.scheme.outline,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _AnimatedFaceSwapCta extends StatefulWidget {
  const _AnimatedFaceSwapCta({
    required this.busy,
    required this.onPressed,
    required this.scheme,
  });

  final bool busy;
  final VoidCallback? onPressed;
  final ColorScheme scheme;

  @override
  State<_AnimatedFaceSwapCta> createState() => _AnimatedFaceSwapCtaState();
}

class _AnimatedFaceSwapCtaState extends State<_AnimatedFaceSwapCta>
    with TickerProviderStateMixin {
  late final AnimationController _pulse;
  late final AnimationController _sheen;

  bool get _highlight => widget.onPressed != null && !widget.busy;

  void _syncAnimators() {
    if (_highlight) {
      if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
      if (!_sheen.isAnimating) _sheen.repeat(reverse: true);
    } else {
      _pulse.stop();
      _sheen.stop();
      _pulse.value = 0;
      _sheen.value = 0;
    }
  }

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1350),
    );
    _sheen = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    _syncAnimators();
  }

  @override
  void didUpdateWidget(covariant _AnimatedFaceSwapCta oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimators();
  }

  @override
  void dispose() {
    _pulse.dispose();
    _sheen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = widget.scheme;
    final busy = widget.busy;
    const fg = AppTheme.ink;

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 240),
      opacity: busy ? 0.88 : (_highlight ? 1.0 : 0.72),
      child: AnimatedBuilder(
        animation: Listenable.merge([_pulse, _sheen]),
        builder: (context, _) {
          final t = _highlight
              ? Curves.easeInOut.transform(_pulse.value)
              : 0.0;
          final w = _highlight ? _sheen.value : 0.0;
          final drift = math.sin(w * math.pi * 2) * 0.22;
          final scale = 1.0 + 0.036 * t;
          final iconWiggle = _highlight ? math.sin(w * math.pi * 2) * 0.09 : 0.0;

          final c0 = Color.lerp(AppTheme.mint, scheme.secondary, t * 0.4) ??
              AppTheme.mint;
          final c2 = Color.lerp(AppTheme.accentDeep, scheme.primary, t * 0.3) ??
              AppTheme.accentDeep;

          return Transform.scale(
            scale: scale,
            alignment: Alignment.center,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: LinearGradient(
                  begin: Alignment(-1.0 + drift, -1.0),
                  end: Alignment(1.0 - drift * 0.45, 1.12),
                  colors: [
                    c0,
                    AppTheme.accent,
                    c2,
                  ],
                  stops: const [0.0, 0.5, 1.0],
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.mint.withValues(
                      alpha: busy ? 0.1 : 0.26 + 0.24 * t,
                    ),
                    blurRadius: busy ? 10 : 20 + 22 * t,
                    spreadRadius: busy ? 0 : -2 + 2 * t,
                    offset: Offset(0, 11 + 7 * t),
                  ),
                  BoxShadow(
                    color: AppTheme.accentDeep.withValues(
                      alpha: busy ? 0.08 : 0.3 + 0.2 * t,
                    ),
                    blurRadius: busy ? 8 : 28 + 18 * t,
                    offset: const Offset(0, 16),
                  ),
                ],
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: widget.onPressed,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (busy)
                          SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: fg,
                            ),
                          )
                        else
                          Transform.rotate(
                            angle: iconWiggle,
                            child: Icon(
                              Icons.face_retouching_natural_rounded,
                              color: fg,
                              size: 26,
                            ),
                          ),
                        const SizedBox(width: 12),
                        Text(
                          busy ? 'Swapping faces…' : 'Face swap',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 17,
                            letterSpacing: -0.25,
                            color: fg,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
