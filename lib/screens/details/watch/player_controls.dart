import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import 'package:aniways/core/helpers.dart';
import 'package:aniways/core/services/image_cache_service.dart';
import 'package:aniways/core/storage/shared_preferences_service.dart';
import 'package:aniways/models/anime_media.dart';
import 'package:aniways/providers/watch_provider.dart';

import 'widgets/locked_controls_overlay.dart';
import 'widgets/player_end_overlay.dart';
import 'widgets/player_gestures.dart';
import 'widgets/player_timeline_seekbar.dart';
import 'widgets/player_top_bar.dart';
import 'widgets/player_transport_bar.dart';

/// Custom, themed player controls overlay designed specifically for Aniways.
///
/// Features:
/// - Double tap left/right to seek ±10s with VLC-style arc overlay
/// - Vertical drag left for brightness, right for volume
/// - Long press for 2× speed boost with on-screen badge
/// - Timeline seekbar with intro and outro highlighted markers
/// - Lock screen button to prevent accidental touches
/// - Auto-next episode countdown card on video finish
/// - Auto-hiding overlay (3.5s idle)
class PlayerControls extends StatefulWidget {
  const PlayerControls({
    super.key,
    required this.wp,
    required this.accent,
    this.anime,
    this.onBack,
    this.onOpenAnime,
  });

  final WatchProvider wp;
  final Color accent;
  final AnimeMedia? anime;
  final VoidCallback? onBack;
  final ValueChanged<AnimeMedia>? onOpenAnime;

  @override
  State<PlayerControls> createState() => _PlayerControlsState();
}

class _PlayerControlsState extends State<PlayerControls>
    with TickerProviderStateMixin {
  late final AnimationController _animCtrl;
  late final Animation<double> _fadeAnimation;

  Timer? _hideTimer;
  bool _isVisible = true;

  // Double tap accumulative seek (VLC style: double-taps accumulate, single taps never seek)
  late final AnimationController _leftSeekAnimCtrl;
  late final Animation<double> _leftSeekFade;
  late final AnimationController _rightSeekAnimCtrl;
  late final Animation<double> _rightSeekFade;
  Timer? _leftSingleTapTimer;
  Timer? _rightSingleTapTimer;
  Timer? _leftSeekDismissTimer;
  Timer? _rightSeekDismissTimer;
  int _accumulatedLeftSeek = 0;
  int _accumulatedRightSeek = 0;
  bool _isLeftSeeking = false;
  bool _isRightSeeking = false;

  // Gesture indicators
  bool _showVolumeIndicator = false;
  bool _showBrightnessIndicator = false;
  Timer? _gestureIndicatorTimer;

  // System gesture exclusion deadzones (prevents accidental volume/brightness
  // shifts when pulling quick settings / notification shade or nav bar)
  bool _ignoreLeftDrag = false;
  bool _ignoreRightDrag = false;
  Offset? _leftTouchDown;
  Offset? _rightTouchDown;

  // Drag direction disambiguation (prevents accidental horizontal or diagonal
  // gestures from triggering volume or brightness adjustments)
  double _leftAccumulatedDx = 0.0;
  double _leftAccumulatedDy = 0.0;
  bool _leftVerticalLocked = false;

  double _rightAccumulatedDx = 0.0;
  double _rightAccumulatedDy = 0.0;
  bool _rightVerticalLocked = false;

  WatchProvider get wp => widget.wp;

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
      value: 1.0,
    );
    _fadeAnimation = CurvedAnimation(
      parent: _animCtrl,
      curve: Curves.easeInOut,
    );

    _leftSeekAnimCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 140),
      reverseDuration: const Duration(milliseconds: 260),
    );
    _leftSeekFade = CurvedAnimation(
      parent: _leftSeekAnimCtrl,
      curve: Curves.easeOut,
      reverseCurve: Curves.easeIn,
    );

    _rightSeekAnimCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 140),
      reverseDuration: const Duration(milliseconds: 260),
    );
    _rightSeekFade = CurvedAnimation(
      parent: _rightSeekAnimCtrl,
      curve: Curves.easeOut,
      reverseCurve: Curves.easeIn,
    );

    wp.isPlayingNotifier.addListener(_onPlayStateChanged);
    _scheduleHide();
  }

  void _onPlayStateChanged() {
    if (wp.isPlayingNotifier.value && _isVisible) {
      _scheduleHide();
    }
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (_isVisible && wp.isPlayingNotifier.value) {
      _hideTimer = Timer(const Duration(milliseconds: 3500), _hideControls);
    }
  }

  void _toggleControls() {
    if (_isVisible) {
      _hideControls();
    } else {
      _showControls();
    }
  }

  void _showControls() {
    if (!_isVisible) {
      setState(() => _isVisible = true);
      _animCtrl.forward();
    }
    _scheduleHide();
  }

  void _hideControls() {
    if (_isVisible) {
      setState(() => _isVisible = false);
      _animCtrl.reverse();
    }
  }

  void _onLeftTap() {
    // Cross-side cancellation: cancel any pending or active right-side taps/seeks
    _rightSingleTapTimer?.cancel();
    _rightSingleTapTimer = null;
    if (_isRightSeeking) {
      _rightSeekDismissTimer?.cancel();
      _rightSeekAnimCtrl.reverse();
      _isRightSeeking = false;
      _accumulatedRightSeek = 0;
    }

    if (_leftSingleTapTimer?.isActive ?? false) {
      // ── CONFIRMED DOUBLE TAP ──
      // This is the 2nd tap within doubleTapTimeout (250ms)!
      _leftSingleTapTimer?.cancel();
      _leftSingleTapTimer = null;

      // Seeking requires video to be initialized
      if (!wp.isVideoInitialized) return;

      if (_isVisible) _hideControls();

      final step = SharedPreferencesService().doubleTapSeekDuration;
      setState(() {
        if (_isLeftSeeking) {
          _accumulatedLeftSeek += step;
        } else {
          _isLeftSeeking = true;
          _accumulatedLeftSeek = step;
        }
      });

      wp.seekRelative(Duration(seconds: -step));
      HapticFeedback.lightImpact();
      _leftSeekAnimCtrl.forward();

      // Reset the visual dismissal timer while user continues double-tapping
      _leftSeekDismissTimer?.cancel();
      _leftSeekDismissTimer = Timer(const Duration(milliseconds: 800), () {
        if (!mounted) return;
        _leftSeekAnimCtrl.reverse().then((_) {
          if (mounted) {
            setState(() {
              _isLeftSeeking = false;
              _accumulatedLeftSeek = 0;
            });
          }
        });
      });
    } else {
      // ── FIRST TAP ──
      // Wait for a possible 2nd tap (double-tap threshold: 250ms).
      // If no 2nd tap arrives, this is strictly a SINGLE TAP:
      // A single tap NEVER seeks! It toggles controls and dismisses seek HUD.
      _leftSingleTapTimer = Timer(const Duration(milliseconds: 250), () {
        if (!mounted) return;
        _leftSingleTapTimer = null;

        // If the seek HUD is lingering, dismiss it immediately on single tap
        if (_isLeftSeeking) {
          _leftSeekDismissTimer?.cancel();
          _leftSeekAnimCtrl.reverse().then((_) {
            if (mounted) {
              setState(() {
                _isLeftSeeking = false;
                _accumulatedLeftSeek = 0;
              });
            }
          });
        }

        _toggleControls();
      });
    }
  }

  void _onRightTap() {
    // Cross-side cancellation: cancel any pending or active left-side taps/seeks
    _leftSingleTapTimer?.cancel();
    _leftSingleTapTimer = null;
    if (_isLeftSeeking) {
      _leftSeekDismissTimer?.cancel();
      _leftSeekAnimCtrl.reverse();
      _isLeftSeeking = false;
      _accumulatedLeftSeek = 0;
    }

    if (_rightSingleTapTimer?.isActive ?? false) {
      // ── CONFIRMED DOUBLE TAP ──
      // This is the 2nd tap within doubleTapTimeout (250ms)!
      _rightSingleTapTimer?.cancel();
      _rightSingleTapTimer = null;

      // Seeking requires video to be initialized
      if (!wp.isVideoInitialized) return;

      if (_isVisible) _hideControls();

      final step = SharedPreferencesService().doubleTapSeekDuration;
      setState(() {
        if (_isRightSeeking) {
          _accumulatedRightSeek += step;
        } else {
          _isRightSeeking = true;
          _accumulatedRightSeek = step;
        }
      });

      wp.seekRelative(Duration(seconds: step));
      HapticFeedback.lightImpact();
      _rightSeekAnimCtrl.forward();

      // Reset the visual dismissal timer while user continues double-tapping
      _rightSeekDismissTimer?.cancel();
      _rightSeekDismissTimer = Timer(const Duration(milliseconds: 800), () {
        if (!mounted) return;
        _rightSeekAnimCtrl.reverse().then((_) {
          if (mounted) {
            setState(() {
              _isRightSeeking = false;
              _accumulatedRightSeek = 0;
            });
          }
        });
      });
    } else {
      // ── FIRST TAP ──
      // Wait for a possible 2nd tap (double-tap threshold: 250ms).
      // If no 2nd tap arrives, this is strictly a SINGLE TAP:
      // A single tap NEVER seeks! It toggles controls and dismisses seek HUD.
      _rightSingleTapTimer = Timer(const Duration(milliseconds: 250), () {
        if (!mounted) return;
        _rightSingleTapTimer = null;

        // If the seek HUD is lingering, dismiss it immediately on single tap
        if (_isRightSeeking) {
          _rightSeekDismissTimer?.cancel();
          _rightSeekAnimCtrl.reverse().then((_) {
            if (mounted) {
              setState(() {
                _isRightSeeking = false;
                _accumulatedRightSeek = 0;
              });
            }
          });
        }

        _toggleControls();
      });
    }
  }

  void _showGestureIndicator({required bool isVolume}) {
    setState(() {
      if (isVolume) {
        _showVolumeIndicator = true;
      } else {
        _showBrightnessIndicator = true;
      }
    });
    _gestureIndicatorTimer?.cancel();
    _gestureIndicatorTimer = Timer(const Duration(milliseconds: 1000), () {
      if (mounted) {
        setState(() {
          _showVolumeIndicator = false;
          _showBrightnessIndicator = false;
        });
      }
    });
  }

  bool _isSystemGestureZone(Offset position) {
    final screenSize = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final topDeadzone = math.max(75.0, padding.top + 45.0);
    final bottomDeadzone = math.max(50.0, padding.bottom + 30.0);
    const sideDeadzone = 32.0;

    final x = position.dx;
    final y = position.dy;

    if (y < topDeadzone) return true;
    if (y > screenSize.height - bottomDeadzone) return true;
    if (x < sideDeadzone || x > screenSize.width - sideDeadzone) return true;

    return false;
  }

  // ── Left Side Drag (Brightness) ──

  void _onLeftDragDown(DragDownDetails details) {
    _leftTouchDown = details.globalPosition;
  }

  void _onLeftDragStart(DragStartDetails details) {
    _leftSingleTapTimer?.cancel();
    _leftSingleTapTimer = null;
    if (_isLeftSeeking) {
      _leftSeekDismissTimer?.cancel();
      _leftSeekAnimCtrl.reverse();
      _isLeftSeeking = false;
      _accumulatedLeftSeek = 0;
    }
    if (_isRightSeeking) {
      _rightSeekDismissTimer?.cancel();
      _rightSeekAnimCtrl.reverse();
      _isRightSeeking = false;
      _accumulatedRightSeek = 0;
    }

    _leftAccumulatedDx = 0.0;
    _leftAccumulatedDy = 0.0;
    _leftVerticalLocked = false;

    if (!SharedPreferencesService().enableSwipeGestures) {
      _ignoreLeftDrag = true;
      return;
    }
    final startPos = _leftTouchDown ?? details.globalPosition;
    _ignoreLeftDrag = _isSystemGestureZone(startPos);
  }

  void _onLeftDragUpdate(DragUpdateDetails details) {
    if (_ignoreLeftDrag) return;

    final dx = details.delta.dx.abs();
    final dy = (details.primaryDelta ?? details.delta.dy).abs();
    _leftAccumulatedDx += dx;
    _leftAccumulatedDy += dy;

    if (!_leftVerticalLocked) {
      // If horizontal displacement equals or exceeds vertical displacement,
      // this is an accidental horizontal swipe. Immediately ignore this gesture.
      if (_leftAccumulatedDx >= _leftAccumulatedDy) {
        _ignoreLeftDrag = true;
        return;
      }

      // Require a minimum vertical movement threshold (10dp) and dominant
      // vertical orientation (dy > dx * 1.25) to confirm a vertical gesture.
      const double threshold = 10.0;
      if (_leftAccumulatedDy >= threshold &&
          _leftAccumulatedDy > _leftAccumulatedDx * 1.25) {
        _leftVerticalLocked = true;
      } else {
        return;
      }
    }

    _scheduleHide();
    final primaryDelta = details.primaryDelta ?? details.delta.dy;
    if (primaryDelta == 0.0) return;
    final delta = -primaryDelta / 180;
    final next = (wp.brightnessNotifier.value + delta).clamp(0.0, 1.0);
    wp.setBrightness(next);
    _showGestureIndicator(isVolume: false);
  }

  void _onLeftDragEnd(DragEndDetails details) {
    _ignoreLeftDrag = false;
    _leftTouchDown = null;
    _leftAccumulatedDx = 0.0;
    _leftAccumulatedDy = 0.0;
    _leftVerticalLocked = false;
  }

  void _onLeftDragCancel() {
    _ignoreLeftDrag = false;
    _leftTouchDown = null;
    _leftAccumulatedDx = 0.0;
    _leftAccumulatedDy = 0.0;
    _leftVerticalLocked = false;
  }

  // ── Left Side Horizontal Drag (Absorbs horizontal gestures safely) ──

  void _onLeftHorizontalDragDown(DragDownDetails details) {
    _leftTouchDown = details.globalPosition;
  }

  void _onLeftHorizontalDragStart(DragStartDetails details) {
    _leftSingleTapTimer?.cancel();
    _leftSingleTapTimer = null;
    if (_isLeftSeeking) {
      _leftSeekDismissTimer?.cancel();
      _leftSeekAnimCtrl.reverse();
      _isLeftSeeking = false;
      _accumulatedLeftSeek = 0;
    }
    if (_isVisible) {
      _scheduleHide();
    }
  }

  void _onLeftHorizontalDragUpdate(DragUpdateDetails details) {
    if (_isVisible) {
      _scheduleHide();
    }
  }

  void _onLeftHorizontalDragEnd(DragEndDetails details) {
    _leftTouchDown = null;
  }

  void _onLeftHorizontalDragCancel() {
    _leftTouchDown = null;
  }

  // ── Right Side Drag (Volume) ──

  void _onRightDragDown(DragDownDetails details) {
    _rightTouchDown = details.globalPosition;
  }

  void _onRightDragStart(DragStartDetails details) {
    _rightSingleTapTimer?.cancel();
    _rightSingleTapTimer = null;
    if (_isLeftSeeking) {
      _leftSeekDismissTimer?.cancel();
      _leftSeekAnimCtrl.reverse();
      _isLeftSeeking = false;
      _accumulatedLeftSeek = 0;
    }
    if (_isRightSeeking) {
      _rightSeekDismissTimer?.cancel();
      _rightSeekAnimCtrl.reverse();
      _isRightSeeking = false;
      _accumulatedRightSeek = 0;
    }

    _rightAccumulatedDx = 0.0;
    _rightAccumulatedDy = 0.0;
    _rightVerticalLocked = false;

    if (!SharedPreferencesService().enableSwipeGestures) {
      _ignoreRightDrag = true;
      return;
    }
    final startPos = _rightTouchDown ?? details.globalPosition;
    _ignoreRightDrag = _isSystemGestureZone(startPos);
  }

  void _onRightDragUpdate(DragUpdateDetails details) {
    if (_ignoreRightDrag) return;

    final dx = details.delta.dx.abs();
    final dy = (details.primaryDelta ?? details.delta.dy).abs();
    _rightAccumulatedDx += dx;
    _rightAccumulatedDy += dy;

    if (!_rightVerticalLocked) {
      // If horizontal displacement equals or exceeds vertical displacement,
      // this is an accidental horizontal swipe. Immediately ignore this gesture.
      if (_rightAccumulatedDx >= _rightAccumulatedDy) {
        _ignoreRightDrag = true;
        return;
      }

      // Require a minimum vertical movement threshold (10dp) and dominant
      // vertical orientation (dy > dx * 1.25) to confirm a vertical gesture.
      const double threshold = 10.0;
      if (_rightAccumulatedDy >= threshold &&
          _rightAccumulatedDy > _rightAccumulatedDx * 1.25) {
        _rightVerticalLocked = true;
      } else {
        return;
      }
    }

    _scheduleHide();
    final primaryDelta = details.primaryDelta ?? details.delta.dy;
    if (primaryDelta == 0.0) return;
    final delta = -primaryDelta / 180;
    final next = (wp.volumeNotifier.value + delta).clamp(0.0, 1.0);
    wp.setVolume(next);
    _showGestureIndicator(isVolume: true);
  }

  void _onRightDragEnd(DragEndDetails details) {
    _ignoreRightDrag = false;
    _rightTouchDown = null;
    _rightAccumulatedDx = 0.0;
    _rightAccumulatedDy = 0.0;
    _rightVerticalLocked = false;
  }

  void _onRightDragCancel() {
    _ignoreRightDrag = false;
    _rightTouchDown = null;
    _rightAccumulatedDx = 0.0;
    _rightAccumulatedDy = 0.0;
    _rightVerticalLocked = false;
  }

  // ── Right Side Horizontal Drag (Absorbs horizontal gestures safely) ──

  void _onRightHorizontalDragDown(DragDownDetails details) {
    _rightTouchDown = details.globalPosition;
  }

  void _onRightHorizontalDragStart(DragStartDetails details) {
    _rightSingleTapTimer?.cancel();
    _rightSingleTapTimer = null;
    if (_isRightSeeking) {
      _rightSeekDismissTimer?.cancel();
      _rightSeekAnimCtrl.reverse();
      _isRightSeeking = false;
      _accumulatedRightSeek = 0;
    }
    if (_isVisible) {
      _scheduleHide();
    }
  }

  void _onRightHorizontalDragUpdate(DragUpdateDetails details) {
    if (_isVisible) {
      _scheduleHide();
    }
  }

  void _onRightHorizontalDragEnd(DragEndDetails details) {
    _rightTouchDown = null;
  }

  void _onRightHorizontalDragCancel() {
    _rightTouchDown = null;
  }

  @override
  void dispose() {
    wp.isPlayingNotifier.removeListener(_onPlayStateChanged);
    _hideTimer?.cancel();
    _leftSingleTapTimer?.cancel();
    _rightSingleTapTimer?.cancel();
    _leftSeekDismissTimer?.cancel();
    _rightSeekDismissTimer?.cancel();
    _gestureIndicatorTimer?.cancel();
    _leftSeekAnimCtrl.dispose();
    _rightSeekAnimCtrl.dispose();
    _animCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: wp.isControlsLockedNotifier,
      builder: (context, isLocked, _) {
        return Stack(
          fit: StackFit.expand,
          children: [
            // ── 1. Background Gradient (Visual only, never blocks touches) ──
            IgnorePointer(
              child: FadeTransition(
                opacity: _fadeAnimation,
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0.0, 0.28, 0.72, 1.0],
                      colors: [
                        Color(0xB3000000),
                        Color(0x00000000),
                        Color(0x00000000),
                        Color(0xD9000000),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // ── 2. Gesture Detection Surface (Always active for swipe & tap) ──
            Positioned.fill(
              child: isLocked
                  ? GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _toggleControls,
                    )
                  : GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _toggleControls,
                      onLongPressStart: (_) {
                        _leftSingleTapTimer?.cancel();
                        _leftSingleTapTimer = null;
                        _rightSingleTapTimer?.cancel();
                        _rightSingleTapTimer = null;
                        if (!SharedPreferencesService()
                            .enableLongPressSpeedBoost) {
                          return;
                        }
                        HapticFeedback.heavyImpact();
                        wp.setSpeedBoost(true);
                      },
                      onLongPressEnd: (_) {
                        if (!SharedPreferencesService()
                            .enableLongPressSpeedBoost) {
                          return;
                        }
                        wp.setSpeedBoost(false);
                      },
                      child: Row(
                        children: [
                          // Left half (brightness + double-tap rewind)
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: _onLeftTap,
                              onVerticalDragDown: _onLeftDragDown,
                              onVerticalDragStart: _onLeftDragStart,
                              onVerticalDragUpdate: _onLeftDragUpdate,
                              onVerticalDragEnd: _onLeftDragEnd,
                              onVerticalDragCancel: _onLeftDragCancel,
                              onHorizontalDragDown: _onLeftHorizontalDragDown,
                              onHorizontalDragStart: _onLeftHorizontalDragStart,
                              onHorizontalDragUpdate:
                                  _onLeftHorizontalDragUpdate,
                              onHorizontalDragEnd: _onLeftHorizontalDragEnd,
                              onHorizontalDragCancel:
                                  _onLeftHorizontalDragCancel,
                            ),
                          ),
                          // Right half (volume + double-tap forward)
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: _onRightTap,
                              onVerticalDragDown: _onRightDragDown,
                              onVerticalDragStart: _onRightDragStart,
                              onVerticalDragUpdate: _onRightDragUpdate,
                              onVerticalDragEnd: _onRightDragEnd,
                              onVerticalDragCancel: _onRightDragCancel,
                              onHorizontalDragDown: _onRightHorizontalDragDown,
                              onHorizontalDragStart:
                                  _onRightHorizontalDragStart,
                              onHorizontalDragUpdate:
                                  _onRightHorizontalDragUpdate,
                              onHorizontalDragEnd: _onRightHorizontalDragEnd,
                              onHorizontalDragCancel:
                                  _onRightHorizontalDragCancel,
                            ),
                          ),
                        ],
                      ),
                    ),
            ),

            // ── 3. Main Controls Overlay ──
            if (isLocked) ...[
              FadeTransition(
                opacity: _fadeAnimation,
                child: IgnorePointer(
                  ignoring: !_isVisible,
                  child: LockedControlsOverlay(wp: wp),
                ),
              ),
              // Persistent buffering indicator when locked
              ListenableBuilder(
                listenable: Listenable.merge([
                  wp,
                  wp.isBufferingNotifier,
                  wp.isInitializedNotifier,
                ]),
                builder: (context, _) {
                  final isStreaming =
                      wp.state == WatchState.loadingStream ||
                      wp.state == WatchState.loading;
                  final isBuffering = wp.isBufferingNotifier.value;
                  final isInit =
                      wp.isInitializedNotifier.value && wp.isVideoInitialized;
                  final isLoading = isStreaming || isBuffering || !isInit;
                  if (!isLoading) return const SizedBox.shrink();

                  return Align(
                    alignment: Alignment.center,
                    child: IgnorePointer(
                      child: M3EProgressIndicator.circularWavy(
                        size: 72,
                        strokeWidth: 3.5,
                        color: widget.accent,
                      ),
                    ),
                  );
                },
              ),
            ] else ...[
              // Center Transport Controls pinned to true physical screen center (no cutout skew)
              Align(
                alignment: Alignment.center,
                child: CenterTransportBar(
                  wp: wp,
                  accent: widget.accent,
                  onInteract: _scheduleHide,
                  controlsAnimation: _fadeAnimation,
                ),
              ),

              // Top and Bottom Bars (fade with controls, respect display cutout)
              FadeTransition(
                opacity: _fadeAnimation,
                child: IgnorePointer(
                  ignoring: !_isVisible,
                  child: SafeArea(
                    top: false,
                    bottom: false,
                    left: true,
                    right: true,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Top Bar pinned to top
                        Align(
                          alignment: Alignment.topCenter,
                          child: ControlsTopBar(
                            wp: wp,
                            accent: widget.accent,
                            anime: widget.anime,
                            onInteract: _scheduleHide,
                            onBack: widget.onBack,
                          ),
                        ),

                        // Seekbar & Duration pinned to bottom
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: TimelineSeekbar(
                            wp: wp,
                            accent: widget.accent,
                            fmt: formatDuration,
                            onInteract: _scheduleHide,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],

            // ── 3b. Double-Tap Seek Arcs (behind Skip pills, pass touches) ──
            IgnorePointer(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  FadeTransition(
                    opacity: _leftSeekFade,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: SeekArcIndicator(
                        isLeft: true,
                        accumulatedSeconds: _accumulatedLeftSeek,
                      ),
                    ),
                  ),
                  FadeTransition(
                    opacity: _rightSeekFade,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: SeekArcIndicator(
                        isLeft: false,
                        accumulatedSeconds: _accumulatedRightSeek,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // ── 4. Floating Skip Intro / Outro / Recap Pills ──
            ValueListenableBuilder<bool>(
              valueListenable: wp.showSkipIntroNotifier,
              builder: (context, showIntro, _) {
                if (!showIntro) return const SizedBox.shrink();
                return Positioned(
                  bottom: 74,
                  right: 16,
                  child: SkipButton(
                    label: 'Skip Intro',
                    accent: widget.accent,
                    autoSkip: wp.autoSkipIntroEnabled,
                    onAutoSkipComplete: () => wp.skipIntro(isAuto: true),
                    onDismiss: () {
                      HapticFeedback.selectionClick();
                      wp.dismissIntro();
                    },
                    onTap: () {
                      HapticFeedback.selectionClick();
                      wp.skipIntro();
                    },
                  ),
                );
              },
            ),

            ValueListenableBuilder<bool>(
              valueListenable: wp.showSkipOutroNotifier,
              builder: (context, showOutro, _) {
                if (!showOutro) return const SizedBox.shrink();
                return Positioned(
                  bottom: 74,
                  right: 16,
                  child: SkipButton(
                    label: 'Skip Outro',
                    accent: widget.accent,
                    autoSkip: wp.autoSkipOutroEnabled,
                    onAutoSkipComplete: () => wp.skipOutro(isAuto: true),
                    onDismiss: () {
                      HapticFeedback.selectionClick();
                      wp.dismissOutro();
                    },
                    onTap: () {
                      HapticFeedback.selectionClick();
                      wp.skipOutro();
                    },
                  ),
                );
              },
            ),

            ValueListenableBuilder<bool>(
              valueListenable: wp.showSkipRecapNotifier,
              builder: (context, showRecap, _) {
                if (!showRecap) return const SizedBox.shrink();
                return Positioned(
                  bottom: 74,
                  right: 16,
                  child: SkipButton(
                    label: 'Skip Recap',
                    accent: widget.accent,
                    autoSkip: wp.autoSkipRecapEnabled,
                    onAutoSkipComplete: () => wp.skipRecap(isAuto: true),
                    onDismiss: () {
                      HapticFeedback.selectionClick();
                      wp.dismissRecap();
                    },
                    onTap: () {
                      HapticFeedback.selectionClick();
                      wp.skipRecap();
                    },
                  ),
                );
              },
            ),

            // ── 5. Auto-Next Episode Countdown Card (Bottom-Right Up Next) ──
            ValueListenableBuilder<int?>(
              valueListenable: wp.autoNextCountdownNotifier,
              builder: (context, countdown, _) {
                if (countdown == null) return const SizedBox.shrink();
                final nextEp = wp.nextEpisode;
                final nextNum =
                    nextEp?.number ?? ((wp.currentEpisode?.number ?? 0) + 1);
                final nextTitle = nextEp?.title.trim() ?? '';
                final thumbUrl =
                    nextEp?.image ??
                    widget.anime?.bannerUrl ??
                    widget.anime?.coverUrl;
                final totalSec = SharedPreferencesService().autoNextDuration
                    .clamp(1, 60);
                final progress = (1.0 - (countdown / totalSec)).clamp(0.0, 1.0);
                final onAccent =
                    ThemeData.estimateBrightnessForColor(widget.accent) ==
                        Brightness.dark
                    ? Colors.white
                    : Colors.black;

                return Positioned(
                  right: 20,
                  bottom: 24,
                  child: AnimatedBuilder(
                    animation: _fadeAnimation,
                    builder: (context, child) => Padding(
                      padding: EdgeInsets.only(
                        bottom: 48.0 * _fadeAnimation.value,
                      ),
                      child: child,
                    ),
                    child: SafeArea(
                      top: false,
                      left: false,
                      child: Container(
                        width: 300,
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: const Color(0xE6121216),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                            width: 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.55),
                              blurRadius: 24,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                12,
                                12,
                                12,
                                10,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: SizedBox(
                                          width: 72,
                                          height: 44,
                                          child: Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              if (thumbUrl != null)
                                                CachedNetworkImage(
                                                  imageUrl: thumbUrl,
                                                  cacheManager:
                                                      ImageCacheService
                                                          .animeImageCache,
                                                  fit: BoxFit.cover,
                                                  errorWidget: (_, _, _) =>
                                                      const ColoredBox(
                                                        color: Color(
                                                          0xFF1F1F26,
                                                        ),
                                                      ),
                                                )
                                              else
                                                const ColoredBox(
                                                  color: Color(0xFF1F1F26),
                                                ),
                                              ColoredBox(
                                                color: Colors.black.withValues(
                                                  alpha: 0.28,
                                                ),
                                              ),
                                              const Center(
                                                child: Icon(
                                                  Icons.play_arrow_rounded,
                                                  color: Colors.white,
                                                  size: 20,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'UP NEXT · ${countdown}s',
                                              style: TextStyle(
                                                color: widget.accent,
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: 0.7,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              nextTitle.isNotEmpty
                                                  ? 'Ep $nextNum · $nextTitle'
                                                  : 'Episode $nextNum',
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                                height: 1.25,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TextButton(
                                          onPressed: () {
                                            HapticFeedback.selectionClick();
                                            wp.cancelAutoNext();
                                          },
                                          style: TextButton.styleFrom(
                                            foregroundColor: Colors.white70,
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 8,
                                            ),
                                            minimumSize: const Size(0, 34),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              side: BorderSide(
                                                color: Colors.white.withValues(
                                                  alpha: 0.16,
                                                ),
                                              ),
                                            ),
                                          ),
                                          child: const Text(
                                            'Cancel',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        flex: 2,
                                        child: FilledButton.icon(
                                          onPressed: () {
                                            HapticFeedback.selectionClick();
                                            wp.playNextEpisode(
                                              context: context,
                                            );
                                          },
                                          icon: const Icon(
                                            Icons.play_arrow_rounded,
                                            size: 17,
                                          ),
                                          label: const Text(
                                            'Play Now',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          style: FilledButton.styleFrom(
                                            backgroundColor: widget.accent,
                                            foregroundColor: onAccent,
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 8,
                                            ),
                                            minimumSize: const Size(0, 34),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            TweenAnimationBuilder<double>(
                              tween: Tween<double>(end: progress),
                              duration: const Duration(milliseconds: 950),
                              builder: (context, val, _) =>
                                  LinearProgressIndicator(
                                    value: val,
                                    minHeight: 3,
                                    backgroundColor: Colors.white.withValues(
                                      alpha: 0.10,
                                    ),
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      widget.accent,
                                    ),
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),

            // ── 5b. Episode Ended / Netflix-style Recommendations Overlay ──
            ListenableBuilder(
              listenable: Listenable.merge([
                wp.isPlaybackEndedNotifier,
                wp.autoNextCountdownNotifier,
              ]),
              builder: (context, _) {
                if (!wp.isPlaybackEndedNotifier.value ||
                    wp.autoNextCountdownNotifier.value != null) {
                  return const SizedBox.shrink();
                }
                return PlayerEndOverlay(
                  wp: wp,
                  anime: widget.anime,
                  accent: widget.accent,
                  onExit: widget.onBack ?? () => Navigator.of(context).pop(),
                  onOpenAnime:
                      widget.onOpenAnime ??
                      (target) => Navigator.of(context).pop(target),
                );
              },
            ),

            // ── 6. Visual HUD Indicators (Always on top, pass touches) ──
            IgnorePointer(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Aspect Ratio Change Pill HUD Indicator
                  ValueListenableBuilder<String?>(
                    valueListenable: wp.aspectRatioNoticeNotifier,
                    builder: (context, notice, _) {
                      if (notice == null) return const SizedBox.shrink();
                      return Positioned(
                        top: 20,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.88),
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: widget.accent,
                                width: 1.4,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.5),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  wp.currentAspectRatioIcon,
                                  color: widget.accent,
                                  size: 17,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  notice,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),

                  // General HUD Notice Indicator (e.g. "Intro Skipped", "Outro Skipped", "Quality: 1080p")
                  ValueListenableBuilder<({String text, IconData icon})?>(
                    valueListenable: wp.hudNoticeNotifier,
                    builder: (context, notice, _) {
                      if (notice == null) return const SizedBox.shrink();
                      return Positioned(
                        top: 20,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.88),
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: widget.accent,
                                width: 1.4,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.5),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  notice.icon,
                                  color: widget.accent,
                                  size: 17,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  notice.text,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),

                  // 2× Speed Boost Pill Indicator
                  ValueListenableBuilder<bool>(
                    valueListenable: wp.isSpeedBoostedNotifier,
                    builder: (context, isBoosted, _) {
                      if (!isBoosted) return const SizedBox.shrink();
                      return Positioned(
                        top: 16,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: widget.accent,
                                width: 1.2,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.fast_forward_rounded,
                                  color: widget.accent,
                                  size: 16,
                                ),
                                const SizedBox(width: 6),
                                const Text(
                                  '2× Speed',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),

                  // VLC-style Left Brightness Vertical Indicator
                  if (_showBrightnessIndicator)
                    Positioned(
                      left: 48,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: ValueListenableBuilder<double>(
                          valueListenable: wp.brightnessNotifier,
                          builder: (context, br, _) {
                            final icon = br <= 0.33
                                ? Icons.brightness_low_rounded
                                : (br <= 0.66
                                      ? Icons.brightness_medium_rounded
                                      : Icons.brightness_high_rounded);
                            return VlcVerticalIndicator(
                              icon: icon,
                              value: br,
                              label: '${(br * 100).round()}%',
                              accent: widget.accent,
                            );
                          },
                        ),
                      ),
                    ),

                  // VLC-style Right Volume Vertical Indicator
                  if (_showVolumeIndicator)
                    Positioned(
                      right: 48,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: ValueListenableBuilder<double>(
                          valueListenable: wp.volumeNotifier,
                          builder: (context, vol, _) {
                            final icon = vol == 0
                                ? Icons.volume_off_rounded
                                : (vol <= 0.5
                                      ? Icons.volume_down_rounded
                                      : Icons.volume_up_rounded);
                            return VlcVerticalIndicator(
                              icon: icon,
                              value: vol,
                              label: '${(vol * 100).round()}%',
                              accent: widget.accent,
                            );
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
