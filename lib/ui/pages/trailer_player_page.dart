import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../../core/theme.dart';
import '../../models/douban_models.dart';
import '../../services/douban_api.dart';

/// Native in-app trailer player using `video_player` (ExoPlayer on Android).
/// Auto-plays on entry, supports seeking, mute, trailer switching, landscape
/// fullscreen, and graceful fallback to external browser if stream fails.
class TrailerPlayerPage extends StatefulWidget {
  const TrailerPlayerPage({
    super.key,
    required this.trailers,
    this.initialIndex = 0,
    this.subjectTitle = '',
    this.controllerBuilder,
  });

  final List<TrailerItem> trailers;
  final int initialIndex;
  final String subjectTitle;

  /// Optional builder for unit/widget tests.
  final VideoPlayerController Function(String url)? controllerBuilder;

  @override
  State<TrailerPlayerPage> createState() => _TrailerPlayerPageState();
}

class _TrailerPlayerPageState extends State<TrailerPlayerPage> {
  VideoPlayerController? _controller;
  late int _currentIndex;
  bool _initializing = true;
  bool _showControls = true;
  bool _isFullscreen = false;
  bool _isMuted = false;
  bool _isDragging = false;
  double _dragPositionMs = 0;
  String? _error;
  Timer? _hideTimer;

  int _loadSeq = 0;

  TrailerItem? get _currentTrailer =>
      widget.trailers.isEmpty ? null : widget.trailers[_currentIndex];

  @override
  void initState() {
    super.initState();
    if (widget.trailers.isEmpty) {
      _currentIndex = 0;
      _initializing = false;
      _error = '暂无可播放的预告片';
    } else {
      _currentIndex = widget.initialIndex.clamp(0, widget.trailers.length - 1);
      _loadTrailer(_currentIndex);
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _controller?.removeListener(_onVideoTick);
    _controller?.dispose();
    _restoreOrientation();
    super.dispose();
  }

  Future<void> _restoreOrientation() async {
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } catch (_) {}
  }

  Future<void> _toggleFullscreen() async {
    final next = !_isFullscreen;
    setState(() => _isFullscreen = next);
    try {
      if (next) {
        await SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.immersiveSticky,
        );
        await SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      } else {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        await SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.portraitUp,
        ]);
      }
    } catch (_) {}
    _scheduleHideControls();
  }

  Future<void> _loadTrailer(int index) async {
    if (widget.trailers.isEmpty) return;
    final seq = ++_loadSeq;
    _hideTimer?.cancel();
    final old = _controller;
    _controller = null;
    if (old != null) {
      old.removeListener(_onVideoTick);
      await old.dispose();
    }

    if (!mounted || seq != _loadSeq) return;
    final safeIdx = index.clamp(0, widget.trailers.length - 1);
    setState(() {
      _currentIndex = safeIdx;
      _initializing = true;
      _error = null;
      _showControls = true;
    });

    final url = _currentTrailer?.videoUrl.trim() ?? '';
    final parsedUri = Uri.tryParse(url);
    final validHttp = parsedUri != null &&
        (parsedUri.scheme == 'http' || parsedUri.scheme == 'https') &&
        parsedUri.host.isNotEmpty;
    if (url.isEmpty || (widget.controllerBuilder == null && !validHttp)) {
      setState(() {
        _initializing = false;
        _error = '该预告片暂无可播放的视频地址';
      });
      return;
    }

    VideoPlayerController? ctrl;
    try {
      ctrl = widget.controllerBuilder != null
          ? widget.controllerBuilder!(url)
          : VideoPlayerController.networkUrl(
              parsedUri!,
              httpHeaders: DoubanApi.trailerHeaders,
            );
      _controller = ctrl;
      ctrl.addListener(_onVideoTick);
      await ctrl.initialize();
      if (!mounted || seq != _loadSeq || _controller != ctrl) {
        ctrl.removeListener(_onVideoTick);
        await ctrl.dispose();
        return;
      }
      await ctrl.setVolume(_isMuted ? 0.0 : 1.0);
      await ctrl.play();
      if (!mounted || seq != _loadSeq || _controller != ctrl) return;
      setState(() {
        _initializing = false;
        _error = null;
      });
      _scheduleHideControls();
    } catch (_) {
      if (ctrl != null && _controller == ctrl) {
        _controller = null;
        ctrl.removeListener(_onVideoTick);
        await ctrl.dispose();
      } else if (ctrl != null) {
        ctrl.removeListener(_onVideoTick);
        await ctrl.dispose();
      }
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _initializing = false;
        _error = '预告片加载失败，可重试或在浏览器中打开';
      });
    }
  }

  void _onVideoTick() {
    if (!mounted) return;
    final ctrl = _controller;
    if (ctrl == null) return;
    if (ctrl.value.hasError && _error == null) {
      setState(() {
        _error = '视频播放出错，请重试或在浏览器打开';
        _showControls = true;
      });
      return;
    }
    if (!_isDragging) {
      setState(() {});
    }
  }

  void _scheduleHideControls() {
    _hideTimer?.cancel();
    if (_controller?.value.isPlaying == true) {
      _hideTimer = Timer(const Duration(seconds: 3), () {
        if (mounted && _controller?.value.isPlaying == true && !_isDragging) {
          setState(() => _showControls = false);
        }
      });
    }
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _scheduleHideControls();
  }

  Future<void> _togglePlayPause() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    if (ctrl.value.isPlaying) {
      await ctrl.pause();
      _hideTimer?.cancel();
      setState(() => _showControls = true);
    } else {
      if (ctrl.value.position >= ctrl.value.duration &&
          ctrl.value.duration > Duration.zero) {
        await ctrl.seekTo(Duration.zero);
      }
      await ctrl.play();
      setState(() {});
      _scheduleHideControls();
    }
  }

  Future<void> _toggleMute() async {
    final ctrl = _controller;
    if (ctrl == null) return;
    final next = !_isMuted;
    setState(() => _isMuted = next);
    await ctrl.setVolume(next ? 0.0 : 1.0);
    _scheduleHideControls();
  }

  Future<void> _openExternally() async {
    final url = _currentTrailer?.videoUrl.trim() ?? '';
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  String _formatDuration(Duration d) {
    final totalSecs = d.inSeconds.clamp(0, 86400);
    final mins = (totalSecs ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSecs % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;
    final value = ctrl?.value;
    final isInitialized = value?.isInitialized == true;
    final isPlaying = value?.isPlaying == true;
    final isBuffering = value?.isBuffering == true;
    final duration = value?.duration ?? Duration.zero;
    final position = _isDragging
        ? Duration(milliseconds: _dragPositionMs.round())
        : (value?.position ?? Duration.zero);
    final maxMs = duration.inMilliseconds > 0
        ? duration.inMilliseconds.toDouble()
        : 1.0;
    final currentMs = position.inMilliseconds.toDouble().clamp(0.0, maxMs);

    return PopScope(
      canPop: !_isFullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isFullscreen) {
          _toggleFullscreen();
        }
      },
      child: Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        top: !_isFullscreen,
        bottom: !_isFullscreen,
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggleControls,
              onDoubleTap: _togglePlayPause,
              child: Center(
                child: _error != null
                    ? _buildErrorView()
                    : isInitialized
                        ? AspectRatio(
                            aspectRatio: value!.aspectRatio > 0
                                ? value.aspectRatio
                                : 16 / 9,
                            child: VideoPlayer(ctrl!),
                          )
                        : const CircularProgressIndicator(
                            color: DoubanColors.green,
                          ),
              ),
            ),
            if ((_initializing || isBuffering) && _error == null && isInitialized)
              const Center(
                child: CircularProgressIndicator(color: DoubanColors.green),
              ),
            IgnorePointer(
              ignoring: !_showControls,
              child: AnimatedOpacity(
                opacity: _showControls ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 200),
                child: Column(
                  children: [
                    Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.black87, Colors.transparent],
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(4, 6, 8, 16),
                      child: Row(
                        children: [
                          IconButton(
                            icon: const Icon(
                              Icons.arrow_back_rounded,
                              color: Colors.white,
                            ),
                            onPressed: () {
                              if (_isFullscreen) {
                                _toggleFullscreen();
                              } else {
                                Navigator.of(context).pop();
                              }
                            },
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  (_currentTrailer?.title.isNotEmpty ?? false)
                                      ? _currentTrailer!.title
                                      : '预告片',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (widget.subjectTitle.isNotEmpty)
                                  Text(
                                    widget.subjectTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 11.5,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: '在浏览器打开',
                            icon: const Icon(
                              Icons.open_in_new_rounded,
                              color: Colors.white70,
                              size: 20,
                            ),
                            onPressed: _openExternally,
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    if (isInitialized && _error == null)
                      Center(
                        child: IconButton(
                          iconSize: 64,
                          onPressed: _togglePlayPause,
                          icon: Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white70,
                                width: 1.5,
                              ),
                            ),
                            child: Icon(
                              isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 38,
                            ),
                          ),
                        ),
                      ),
                    const Spacer(),
                    Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [Colors.black87, Colors.transparent],
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(12, 16, 12, 10),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.trailers.length > 1 && !_isFullscreen)
                            SizedBox(
                              height: 32,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: widget.trailers.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(width: 8),
                                itemBuilder: (_, i) {
                                  final selected = i == _currentIndex;
                                  return ChoiceChip(
                                    label: Text(
                                      '预告片 ${i + 1}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: selected
                                            ? Colors.white
                                            : Colors.white70,
                                      ),
                                    ),
                                    selected: selected,
                                    showCheckmark: false,
                                    visualDensity: VisualDensity.compact,
                                    backgroundColor: Colors.white12,
                                    selectedColor: DoubanColors.green,
                                    side: BorderSide.none,
                                    onSelected: (_) => _loadTrailer(i),
                                  );
                                },
                              ),
                            ),
                          Row(
                            children: [
                              Text(
                                _formatDuration(position),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                ),
                              ),
                              Expanded(
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    activeTrackColor: DoubanColors.green,
                                    inactiveTrackColor: Colors.white24,
                                    thumbColor: DoubanColors.green,
                                    thumbShape: const RoundSliderThumbShape(
                                      enabledThumbRadius: 6,
                                    ),
                                    trackHeight: 3,
                                  ),
                                  child: Slider(
                                    value: currentMs,
                                    min: 0,
                                    max: maxMs,
                                    onChangeStart: (v) {
                                      _hideTimer?.cancel();
                                      setState(() {
                                        _isDragging = true;
                                        _dragPositionMs = v;
                                      });
                                    },
                                    onChanged: (v) {
                                      setState(() => _dragPositionMs = v);
                                    },
                                    onChangeEnd: (v) async {
                                      setState(() => _isDragging = false);
                                      await ctrl?.seekTo(
                                        Duration(milliseconds: v.round()),
                                      );
                                      _scheduleHideControls();
                                    },
                                  ),
                                ),
                              ),
                              Text(
                                _formatDuration(duration),
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: Icon(
                                  _isMuted
                                      ? Icons.volume_off_rounded
                                      : Icons.volume_up_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                                onPressed: _toggleMute,
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: Icon(
                                  _isFullscreen
                                      ? Icons.fullscreen_exit_rounded
                                      : Icons.fullscreen_rounded,
                                  color: Colors.white,
                                  size: 22,
                                ),
                                onPressed: _toggleFullscreen,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildErrorView() {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: Colors.white70,
            size: 44,
          ),
          const SizedBox(height: 12),
          Text(
            _error ?? '播放失败',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 14),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            children: [
              FilledButton.icon(
                onPressed: () => _loadTrailer(_currentIndex),
                style: FilledButton.styleFrom(
                  backgroundColor: DoubanColors.green,
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('重试'),
              ),
              OutlinedButton.icon(
                onPressed: _openExternally,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white38),
                ),
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const Text('浏览器打开'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
