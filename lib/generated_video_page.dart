import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import 'app_theme.dart';
import 'services/video_download.dart';
import 'video_editor_page.dart';

/// Plays a network URL or a local file (e.g. Segmind hex-decoded output).
class GeneratedVideoPage extends StatefulWidget {
  const GeneratedVideoPage.network({super.key, required this.videoUrl})
      : videoFile = null;

  const GeneratedVideoPage.file({super.key, required this.videoFile})
      : videoUrl = null;

  final String? videoUrl;
  final File? videoFile;

  @override
  State<GeneratedVideoPage> createState() => _GeneratedVideoPageState();
}

class _GeneratedVideoPageState extends State<GeneratedVideoPage>
    with TickerProviderStateMixin {
  late final VideoPlayerController _controller;
  Future<void>? _init;

  bool _videoReady = false;
  bool _revealUi = false;
  bool _loadingEdit = false;

  /// Netflix-style: toolbar + bottom deck visibility.
  bool _chromeVisible = true;
  late AnimationController _chromePanel;

  /// While dragging the scrubber, holds the preview position in ms.
  double? _scrubValue;
  bool _scrubbing = false;

  static const List<double> _speedSteps = [
    0.5,
    0.75,
    1.0,
    1.25,
    1.5,
    2.0,
  ];

  bool _immersive = false;
  bool _lockPortrait = false;
  bool _miniPlayer = false;
  bool _loop = false;
  double _speed = 1.0;

  @override
  void initState() {
    super.initState();
    _chromePanel = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    )..value = 1.0;
    _controller = widget.videoFile != null
        ? VideoPlayerController.file(widget.videoFile!)
        : VideoPlayerController.networkUrl(Uri.parse(widget.videoUrl!));
    _controller.addListener(() {
      if (mounted) setState(() {});
    });
    _init = _controller.initialize().then((_) async {
      if (!mounted) return;
      await _controller.setLooping(_loop);
      await _controller.setPlaybackSpeed(_speed);
      if (!mounted) return;
      setState(() {
        _videoReady = true;
      });
      _controller.play();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() => _revealUi = true);
        }
      });
    });
  }

  void _skipSeconds(int delta) {
    final d = _controller.value.duration;
    var p = _controller.value.position + Duration(seconds: delta);
    if (p < Duration.zero) p = Duration.zero;
    if (p > d) p = d;
    unawaited(_controller.seekTo(p));
  }

  void _toggleChrome() {
    setState(() {
      _chromeVisible = !_chromeVisible;
      if (_chromeVisible) {
        unawaited(_chromePanel.forward());
      } else {
        unawaited(_chromePanel.reverse());
      }
    });
  }

  Future<void> _setImmersive(bool on) async {
    if (on) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    if (mounted) setState(() => _immersive = on);
  }

  Future<void> _setPortraitLock(bool on) async {
    if (on) {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
    } else {
      await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    }
    if (mounted) setState(() => _lockPortrait = on);
  }

  Future<void> _toggleMute() async {
    final muted = _controller.value.volume < 0.01;
    await _controller.setVolume(muted ? 1.0 : 0.0);
    if (mounted) setState(() {});
  }

  Future<void> _cycleSpeed() async {
    var i = _speedSteps.indexWhere((s) => (s - _speed).abs() < 0.001);
    if (i < 0) i = 2;
    i = (i + 1) % _speedSteps.length;
    _speed = _speedSteps[i];
    await _controller.setPlaybackSpeed(_speed);
    if (mounted) setState(() {});
  }

  Future<void> _toggleLoop() async {
    _loop = !_loop;
    await _controller.setLooping(_loop);
    if (mounted) setState(() {});
  }

  Future<void> _openVideoEditor() async {
    setState(() => _loadingEdit = true);
    try {
      final file = widget.videoFile != null
          ? widget.videoFile!
          : await downloadVideoToTempFile(widget.videoUrl!);
      if (!mounted) return;
      setState(() => _loadingEdit = false);
      await Navigator.of(context).push<void>(
        AppTheme.fadeSlideRoute<void>(VideoEditorPage(videoFile: file)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingEdit = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not open editor: $e')));
    }
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _chromePanel.dispose();
    _controller.dispose();
    super.dispose();
  }

  String _speedLabel() {
    for (final s in _speedSteps) {
      if ((s - _speed).abs() < 0.001) {
        return s == s.roundToDouble()
            ? '${s.toStringAsFixed(0)}×'
            : '${s.toString()}×';
      }
    }
    return '${_speed.toStringAsFixed(2)}×';
  }

  Widget _buildVideoStack(BoxConstraints constraints) {
    final ar = _controller.value.aspectRatio;
    final maxW = constraints.maxWidth - 40;
    final maxH = constraints.maxHeight;
    var w = maxW;
    var h = w / ar;
    if (h > maxH) {
      h = maxH;
      w = h * ar;
    }

    if (_miniPlayer) {
      final bottomPad = MediaQuery.paddingOf(context).bottom + 8;
      return Stack(
        alignment: Alignment.center,
        children: [
          ColoredBox(
            color: Colors.black.withValues(alpha: 0.92),
            child: Center(
              child: TextButton.icon(
                onPressed: () => setState(() => _miniPlayer = false),
                icon: const Icon(Icons.open_in_full_rounded),
                label: const Text('Expand player'),
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white70,
                ),
              ),
            ),
          ),
          Positioned(
            right: 12,
            bottom: bottomPad,
            child: Material(
              elevation: 16,
              color: Colors.black,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => setState(() => _miniPlayer = false),
                child: SizedBox(
                  width: 168,
                  height: 168 / ar,
                  child: VideoPlayer(_controller),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Stack(
      alignment: Alignment.center,
      children: [
        GestureDetector(
          onTap: () {
            if (_scrubbing) return;
            _toggleChrome();
          },
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Hero(
              tag: AppTheme.previewHeroTag,
              child: Material(
                color: Colors.transparent,
                child: _CinemaVideoFrame(
                  width: w,
                  height: h,
                  child: VideoPlayer(_controller),
                ),
              ),
            ),
          ),
        ),
        if (!_chromeVisible && !_controller.value.isPlaying)
          Material(
            color: Colors.transparent,
            child: IconButton(
              iconSize: 88,
              color: Colors.white,
              onPressed: () {
                unawaited(_controller.play());
                setState(() {});
              },
              icon: Icon(
                Icons.play_circle_rounded,
                size: 88,
                shadows: const [
                  Shadow(
                    blurRadius: 16,
                    color: Colors.black54,
                  ),
                ],
              ),
            ),
          ),
      ],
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
        extendBodyBehindAppBar: true,
        appBar: (_controller.value.isInitialized &&
                (!_chromeVisible || _immersive))
            ? null
            : AppBar(
                title: const Text('Your video'),
                actions: [
                  if (_videoReady && !_loadingEdit)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: FilledButton.tonalIcon(
                        onPressed: _openVideoEditor,
                        icon: const Icon(Icons.tune_rounded, size: 20),
                        label: const Text('Edit'),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ),
                  if (_loadingEdit)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                ],
              ),
        body: FutureBuilder<void>(
          future: _init,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const _AmbientVideoLoader();
            }
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(22),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.cloud_off_rounded,
                            size: 48,
                            color: scheme.error,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Could not load video',
                            style: textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${snapshot.error}',
                            textAlign: TextAlign.center,
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurface.withValues(alpha: 0.65),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }
            if (!_controller.value.isInitialized) {
              return const Center(child: Text('Video not ready.'));
            }

            return AnimatedOpacity(
              opacity: _revealUi ? 1 : 0,
              duration: const Duration(milliseconds: 520),
              curve: Curves.easeOutCubic,
              child: SafeArea(
                top: !_chromeVisible && !_immersive,
                bottom: false,
                child: Column(
                  children: [
                    if (_chromeVisible && !_immersive)
                      const SizedBox(height: kToolbarHeight + 12),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          return _buildVideoStack(constraints);
                        },
                      ),
                    ),
                    SizeTransition(
                      sizeFactor: _chromePanel,
                      axisAlignment: -1,
                      child: FadeTransition(
                        opacity: _chromePanel,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(height: 20),
                            Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(20, 0, 20, 12),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: AppTheme.surfaceElevated
                                      .withValues(alpha: 0.92),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.08),
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    14,
                                    16,
                                    14,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.center,
                                        children: [
                                          SizedBox(
                                            width: 56,
                                            child: Text(
                                              _formatDuration(
                                                _scrubbing &&
                                                        _scrubValue != null
                                                    ? Duration(
                                                        milliseconds: _scrubValue!
                                                            .round(),
                                                      )
                                                    : _controller
                                                        .value.position,
                                              ),
                                              style: textTheme.labelMedium
                                                  ?.copyWith(
                                                fontFeatures: const [
                                                  FontFeature.tabularFigures(),
                                                ],
                                                color: AppTheme.mint,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          Expanded(
                                            child: _CinemaScrubber(
                                              controller: _controller,
                                              scrubValue: _scrubValue,
                                              scrubbing: _scrubbing,
                                              onScrubStart: () {
                                                setState(() {
                                                  _scrubbing = true;
                                                  _chromeVisible = true;
                                                });
                                                unawaited(_chromePanel.forward());
                                              },
                                              onScrubUpdate: (ms) => setState(
                                                () => _scrubValue = ms,
                                              ),
                                              onScrubEnd: () => setState(() {
                                                _scrubbing = false;
                                                _scrubValue = null;
                                              }),
                                            ),
                                          ),
                                          SizedBox(
                                            width: 56,
                                            child: Text(
                                              _formatDuration(
                                                _controller.value.duration,
                                              ),
                                              textAlign: TextAlign.end,
                                              style: textTheme.labelMedium
                                                  ?.copyWith(
                                                fontFeatures: const [
                                                  FontFeature.tabularFigures(),
                                                ],
                                                color: scheme.onSurface
                                                    .withValues(alpha: 0.55),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      _CinemaTransportRow(
                                        isPlaying:
                                            _controller.value.isPlaying,
                                        onPlayPause: () {
                                          setState(() {
                                            if (_controller.value.isPlaying) {
                                              _controller.pause();
                                            } else {
                                              _controller.play();
                                            }
                                          });
                                        },
                                        onSkipBack: () => _skipSeconds(-10),
                                        onSkipForward: () => _skipSeconds(10),
                                      ),
                                      const SizedBox(height: 12),
                                      _CinemaExtraControls(
                                        speedLabel: _speedLabel(),
                                        onSpeed: () => unawaited(_cycleSpeed()),
                                        loop: _loop,
                                        onLoop: () => unawaited(_toggleLoop()),
                                        onMute: () => unawaited(_toggleMute()),
                                        controller: _controller,
                                        immersive: _immersive,
                                        onImmersive: () => unawaited(
                                          _setImmersive(!_immersive),
                                        ),
                                        lockPortrait: _lockPortrait,
                                        onPortraitLock: () => unawaited(
                                          _setPortraitLock(!_lockPortrait),
                                        ),
                                        miniPlayer: _miniPlayer,
                                        onMiniPlayer: () {
                                          setState(
                                            () => _miniPlayer = !_miniPlayer,
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(
                      height: MediaQuery.paddingOf(context).bottom + 12,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _CinemaExtraControls extends StatelessWidget {
  const _CinemaExtraControls({
    required this.speedLabel,
    required this.onSpeed,
    required this.loop,
    required this.onLoop,
    required this.onMute,
    required this.controller,
    required this.immersive,
    required this.onImmersive,
    required this.lockPortrait,
    required this.onPortraitLock,
    required this.miniPlayer,
    required this.onMiniPlayer,
  });

  final String speedLabel;
  final VoidCallback onSpeed;
  final bool loop;
  final VoidCallback onLoop;
  final VoidCallback onMute;
  final VideoPlayerController controller;
  final bool immersive;
  final VoidCallback onImmersive;
  final bool lockPortrait;
  final VoidCallback onPortraitLock;
  final bool miniPlayer;
  final VoidCallback onMiniPlayer;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mutedIconColor =
        scheme.onSurface.withValues(alpha: 0.82);

    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 2,
      runSpacing: 6,
      children: [
        ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final muted = controller.value.volume < 0.01;
            return IconButton.filledTonal(
              tooltip: muted ? 'Unmute' : 'Mute',
              onPressed: onMute,
              icon: Icon(
                muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
              ),
              style: IconButton.styleFrom(foregroundColor: mutedIconColor),
            );
          },
        ),
        FilledButton.tonal(
          onPressed: onSpeed,
          style: FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          ),
          child: Text(speedLabel),
        ),
        IconButton.filledTonal(
          tooltip: loop ? 'Loop on' : 'Loop off',
          onPressed: onLoop,
          icon: const Icon(Icons.repeat_rounded),
          style: IconButton.styleFrom(
            foregroundColor: loop ? scheme.primary : mutedIconColor,
          ),
        ),
        IconButton.filledTonal(
          tooltip: immersive ? 'Exit edge-to-edge' : 'Immersive fullscreen',
          onPressed: onImmersive,
          icon: Icon(
            immersive
                ? Icons.fullscreen_exit_rounded
                : Icons.fullscreen_rounded,
          ),
          style: IconButton.styleFrom(foregroundColor: mutedIconColor),
        ),
        IconButton.filledTonal(
          tooltip: lockPortrait ? 'Allow rotation' : 'Lock portrait',
          onPressed: onPortraitLock,
          icon: Icon(
            lockPortrait
                ? Icons.screen_lock_portrait_rounded
                : Icons.screen_rotation_rounded,
          ),
          style: IconButton.styleFrom(
            foregroundColor: lockPortrait ? scheme.primary : mutedIconColor,
          ),
        ),
        IconButton.filledTonal(
          tooltip: miniPlayer ? 'Exit mini player' : 'Mini player (corner)',
          onPressed: onMiniPlayer,
          icon: Icon(
            miniPlayer
                ? Icons.fit_screen_rounded
                : Icons.picture_in_picture_alt_outlined,
          ),
          style: IconButton.styleFrom(foregroundColor: mutedIconColor),
        ),
      ],
    );
  }
}

/// Framed “cinema” surface: layered shadow, hairline border, top highlight.
class _CinemaVideoFrame extends StatelessWidget {
  const _CinemaVideoFrame({
    required this.width,
    required this.height,
    required this.child,
  });

  final double width;
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const r = 24.0;
    return SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(r),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.55),
              blurRadius: 40,
              offset: const Offset(0, 18),
              spreadRadius: -2,
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.38),
              blurRadius: 14,
              offset: const Offset(0, 7),
            ),
          ],
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(r),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.09),
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(r),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(
                  color: Colors.black,
                  child: child,
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 3,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.white.withValues(alpha: 0.14),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CinemaScrubber extends StatelessWidget {
  const _CinemaScrubber({
    required this.controller,
    required this.scrubValue,
    required this.scrubbing,
    required this.onScrubStart,
    required this.onScrubUpdate,
    required this.onScrubEnd,
  });

  final VideoPlayerController controller;
  final double? scrubValue;
  final bool scrubbing;
  final VoidCallback onScrubStart;
  final void Function(double ms) onScrubUpdate;
  final VoidCallback onScrubEnd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final v = controller.value;
    final totalMs = v.duration.inMilliseconds;
    final maxX = totalMs > 0 ? totalMs.toDouble() : 1.0;
    final double posMs;
    if (scrubbing && scrubValue != null) {
      posMs = scrubValue!.clamp(0.0, maxX);
    } else {
      posMs = v.position.inMilliseconds.clamp(0, totalMs).toDouble();
    }

    return SliderTheme(
      data: SliderThemeData(
        trackHeight: 6,
        trackShape: const RoundedRectSliderTrackShape(),
        thumbShape: const _MintGlowThumbShape(),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 20),
        overlayColor: AppTheme.mint.withValues(alpha: 0.2),
        activeTrackColor: scheme.primary.withValues(alpha: 0.95),
        inactiveTrackColor: Colors.white.withValues(alpha: 0.14),
        thumbColor: AppTheme.mint,
      ),
      child: Slider(
        value: posMs.clamp(0.0, maxX),
        max: maxX,
        onChangeStart: (_) => onScrubStart(),
        onChanged: (x) {
          onScrubUpdate(x);
          unawaited(
            controller.seekTo(Duration(milliseconds: x.round())),
          );
        },
        onChangeEnd: (_) => onScrubEnd(),
      ),
    );
  }
}

class _MintGlowThumbShape extends SliderComponentShape {
  const _MintGlowThumbShape();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size(22, 22);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    const r = 9.0;
    final path = Path()..addOval(Rect.fromCircle(center: center, radius: r));
    canvas.drawShadow(path, Colors.black87, 5, false);
    canvas.drawCircle(center, r, Paint()..color = AppTheme.mint);
    canvas.drawCircle(
      center,
      r - 1,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }
}

class _CinemaTransportRow extends StatelessWidget {
  const _CinemaTransportRow({
    required this.isPlaying,
    required this.onPlayPause,
    required this.onSkipBack,
    required this.onSkipForward,
  });

  final bool isPlaying;
  final VoidCallback onPlayPause;
  final VoidCallback onSkipBack;
  final VoidCallback onSkipForward;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurface.withValues(
          alpha: 0.75,
        );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        IconButton.filledTonal(
          style: IconButton.styleFrom(
            minimumSize: const Size(48, 48),
            foregroundColor: muted,
          ),
          onPressed: onSkipBack,
          icon: const Icon(Icons.replay_10_rounded, size: 28),
        ),
        const SizedBox(width: 10),
        _HeroPlayPulseButton(
          isPlaying: isPlaying,
          onPressed: onPlayPause,
        ),
        const SizedBox(width: 10),
        IconButton.filledTonal(
          style: IconButton.styleFrom(
            minimumSize: const Size(48, 48),
            foregroundColor: muted,
          ),
          onPressed: onSkipForward,
          icon: const Icon(Icons.forward_10_rounded, size: 28),
        ),
      ],
    );
  }
}

class _HeroPlayPulseButton extends StatefulWidget {
  const _HeroPlayPulseButton({
    required this.isPlaying,
    required this.onPressed,
  });

  final bool isPlaying;
  final VoidCallback onPressed;

  @override
  State<_HeroPlayPulseButton> createState() => _HeroPlayPulseButtonState();
}

class _HeroPlayPulseButtonState extends State<_HeroPlayPulseButton>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  void _handleTap() {
    widget.onPressed();
    unawaited(
      _pulse.forward(from: 0).whenComplete(() {
        if (mounted) _pulse.reverse();
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(_pulse.value);
        final scale = 1.0 + 0.085 * t;
        return Transform.scale(
          scale: scale,
          child: child,
        );
      },
      child: GestureDetector(
        onTap: _handleTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: 72,
          height: 72,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                AppTheme.mint,
                AppTheme.accentDeep,
              ],
            ),
            boxShadow: [
              BoxShadow(
                color: AppTheme.accentDeep.withValues(alpha: 0.42),
                blurRadius: 20,
                offset: const Offset(0, 9),
              ),
            ],
          ),
          child: Icon(
            widget.isPlaying
                ? Icons.pause_rounded
                : Icons.play_arrow_rounded,
            color: AppTheme.ink,
            size: 38,
          ),
        ),
      ),
    );
  }
}

/// Soft pulsing glow behind the indeterminate spinner while the clip loads.
class _AmbientVideoLoader extends StatefulWidget {
  const _AmbientVideoLoader();

  @override
  State<_AmbientVideoLoader> createState() => _AmbientVideoLoaderState();
}

class _AmbientVideoLoaderState extends State<_AmbientVideoLoader>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) {
        final v = Curves.easeInOutCubic.transform(_pulse.value);
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: scheme.primary.withValues(alpha: 0.08 + 0.2 * v),
                      blurRadius: 28 + 24 * v,
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: scheme.primary,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 22),
              child!,
            ],
          ),
        );
      },
      child: Text(
        'Loading your clip…',
        style: textTheme.titleMedium?.copyWith(
          color: scheme.onSurface.withValues(alpha: 0.72),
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
