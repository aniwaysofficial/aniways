import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:aniways/core/storage/shared_preferences_service.dart';
import 'package:aniways/providers/watch_provider.dart';

/// Center playback controls: Rewind, Play/Pause/Buffering, and Fast-Forward.
class CenterTransportBar extends StatelessWidget {
  const CenterTransportBar({
    super.key,
    required this.wp,
    required this.accent,
    required this.onInteract,
    required this.controlsAnimation,
  });

  final WatchProvider wp;
  final Color accent;
  final VoidCallback onInteract;
  final Animation<double> controlsAnimation;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: wp.isInitializedNotifier,
      builder: (context, isInitialized, _) {
        final seekStep = SharedPreferencesService().doubleTapSeekDuration;
        final rewindIcon = switch (seekStep) {
          5 => Icons.replay_5_rounded,
          30 => Icons.replay_30_rounded,
          _ => Icons.replay_10_rounded,
        };
        final forwardIcon = switch (seekStep) {
          5 => Icons.forward_5_rounded,
          30 => Icons.forward_30_rounded,
          _ => Icons.forward_10_rounded,
        };

        return Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Rewind (fades with controls overlay)
            FadeTransition(
              opacity: controlsAnimation,
              child: AnimatedBuilder(
                animation: controlsAnimation,
                builder: (context, child) {
                  return IgnorePointer(
                    ignoring: controlsAnimation.value <= 0.05,
                    child: child,
                  );
                },
                child: IconButton(
                  icon: Icon(
                    rewindIcon,
                    color: isInitialized ? Colors.white : Colors.white38,
                    size: 34,
                  ),
                  onPressed: isInitialized
                      ? () {
                          HapticFeedback.selectionClick();
                          wp.seekRelative(Duration(seconds: -seekStep));
                          onInteract();
                        }
                      : null,
                ),
              ),
            ),

            const SizedBox(width: 28),

            // Center Play / Pause / Buffering Indicator
            // When buffering/loading: persistent spinner (always visible, true screen center)
            // When playing/paused: Play/Pause button (fades with controls overlay)
            // When loading AND controls overlay visible: spinner surrounds the Play/Pause button!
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

                return SizedBox(
                  width: 86,
                  height: 86,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Loading / Buffering Spinner (always visible at opacity 1 when loading)
                      if (isLoading)
                        IgnorePointer(
                          child: SizedBox(
                            width: 86,
                            height: 86,
                            child: CircularProgressIndicator(
                              strokeWidth: 4,
                              strokeCap: StrokeCap.round,
                              valueColor: AlwaysStoppedAnimation<Color>(accent),
                            ),
                          ),
                        ),

                      // Play / Pause Button (fades in/out with controls overlay)
                      FadeTransition(
                        opacity: controlsAnimation,
                        child: AnimatedBuilder(
                          animation: controlsAnimation,
                          builder: (context, child) {
                            return IgnorePointer(
                              ignoring: controlsAnimation.value <= 0.05,
                              child: child,
                            );
                          },
                          child: ValueListenableBuilder<bool>(
                            valueListenable: wp.isPlayingNotifier,
                            builder: (context, isPlaying, _) {
                              return Container(
                                width: 82,
                                height: 82,
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.60),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: isLoading
                                        ? Colors.white24
                                        : Colors.white38,
                                    width: 1.5,
                                  ),
                                ),
                                child: IconButton(
                                  padding: EdgeInsets.zero,
                                  icon: Icon(
                                    isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    color: Colors.white,
                                    size: 52,
                                  ),
                                  onPressed: isInit
                                      ? () {
                                          HapticFeedback.selectionClick();
                                          wp.togglePlay();
                                          onInteract();
                                        }
                                      : null,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),

            const SizedBox(width: 28),

            // Forward (fades with controls overlay)
            FadeTransition(
              opacity: controlsAnimation,
              child: AnimatedBuilder(
                animation: controlsAnimation,
                builder: (context, child) {
                  return IgnorePointer(
                    ignoring: controlsAnimation.value <= 0.05,
                    child: child,
                  );
                },
                child: IconButton(
                  icon: Icon(
                    forwardIcon,
                    color: isInitialized ? Colors.white : Colors.white38,
                    size: 34,
                  ),
                  onPressed: isInitialized
                      ? () {
                          HapticFeedback.selectionClick();
                          wp.seekRelative(Duration(seconds: seekStep));
                          onInteract();
                        }
                      : null,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Floating action button to quickly skip opening/ending sequences.
class SkipButton extends StatefulWidget {
  const SkipButton({
    super.key,
    required this.label,
    required this.accent,
    required this.onTap,
    this.autoSkip = false,
    this.autoSkipDuration = const Duration(milliseconds: 2500),
    this.onAutoSkipComplete,
    this.onDismiss,
  });

  final String label;
  final Color accent;
  final VoidCallback onTap;
  final bool autoSkip;
  final Duration autoSkipDuration;
  final VoidCallback? onAutoSkipComplete;
  final VoidCallback? onDismiss;

  @override
  State<SkipButton> createState() => _SkipButtonState();
}

class _SkipButtonState extends State<SkipButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progressCtrl;

  @override
  void initState() {
    super.initState();
    _progressCtrl = AnimationController(
      vsync: this,
      duration: widget.autoSkipDuration,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          widget.onAutoSkipComplete?.call();
        }
      });
    if (widget.autoSkip) {
      _progressCtrl.forward();
    }
  }

  @override
  void didUpdateWidget(covariant SkipButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.autoSkip != oldWidget.autoSkip) {
      if (widget.autoSkip) {
        _progressCtrl.forward(from: 0.0);
      } else {
        _progressCtrl.reset();
      }
    }
  }

  @override
  void dispose() {
    _progressCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pill = Material(
      color: Colors.black.withValues(alpha: 0.85),
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            if (widget.autoSkip)
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _progressCtrl,
                  builder: (context, _) => FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: _progressCtrl.value,
                    child: ColoredBox(
                      color: widget.accent.withValues(alpha: 0.35),
                    ),
                  ),
                ),
              ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: widget.accent, width: 1.4),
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
                  Text(
                    widget.label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (!widget.autoSkip || widget.onDismiss == null) {
      return pill;
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: Colors.black.withValues(alpha: 0.85),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onDismiss,
            customBorder: const CircleBorder(),
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.28),
                  width: 1.2,
                ),
              ),
              child: Icon(
                Icons.close_rounded,
                color: Colors.white.withValues(alpha: 0.85),
                size: 16,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        pill,
      ],
    );
  }
}
