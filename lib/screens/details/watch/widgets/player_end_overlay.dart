import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:aniways/core/widgets/anime_card.dart';
import 'package:aniways/models/anime_media.dart';
import 'package:aniways/providers/watch_provider.dart';

/// Netflix-style end-of-episode overlay shown in landscape fullscreen when
/// playback finishes and no auto-next countdown is active.
class PlayerEndOverlay extends StatefulWidget {
  const PlayerEndOverlay({
    super.key,
    required this.wp,
    required this.anime,
    required this.accent,
    required this.onExit,
    required this.onOpenAnime,
  });

  final WatchProvider wp;
  final AnimeMedia? anime;
  final Color accent;
  final VoidCallback onExit;
  final ValueChanged<AnimeMedia> onOpenAnime;

  @override
  State<PlayerEndOverlay> createState() => _PlayerEndOverlayState();
}

class _PlayerEndOverlayState extends State<PlayerEndOverlay> {
  late final Future<({AnimeMedia? sequel, List<AnimeMedia> recommendations})>
      _suggestionsFuture;

  @override
  void initState() {
    super.initState();
    _suggestionsFuture = widget.wp.hasNextEpisode
        ? Future.value((sequel: null, recommendations: const <AnimeMedia>[]))
        : widget.wp.loadEndScreenSuggestions();
  }

  String _formatAiringCountdown(NextAiring next) {
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final diffSec = next.airingAt - nowSec;
    if (diffSec <= 0) {
      return 'Episode ${next.episode} aired recently';
    }
    final days = diffSec ~/ 86400;
    final hours = (diffSec % 86400) ~/ 3600;
    final mins = (diffSec % 3600) ~/ 60;
    if (days > 0) {
      return 'Episode ${next.episode} airs in ${days}d ${hours}h';
    }
    if (hours > 0) {
      return 'Episode ${next.episode} airs in ${hours}h ${mins}m';
    }
    return 'Episode ${next.episode} airs in ${mins}m';
  }

  @override
  Widget build(BuildContext context) {
    final wp = widget.wp;
    final anime = widget.anime;
    final epNum = wp.currentEpisode?.number;
    final hasNext = wp.hasNextEpisode;
    final isAiring = anime?.isAiring ?? false;
    final nextAiring = anime?.nextAiring;

    final onAccent =
        ThemeData.estimateBrightnessForColor(widget.accent) == Brightness.dark
            ? Colors.white
            : Colors.black;

    final String heading;
    final String subheading;
    if (hasNext) {
      heading = epNum != null ? 'Episode $epNum Finished' : 'Episode Finished';
      subheading = 'Ready for the next episode';
    } else if (isAiring) {
      heading = "You're Caught Up";
      subheading = nextAiring != null
          ? _formatAiringCountdown(nextAiring)
          : (epNum != null
                ? 'Episode $epNum finished · Waiting for next episode'
                : 'Waiting for next episode');
    } else {
      heading = epNum != null ? 'Episode $epNum Finished' : 'Series Finished';
      subheading = 'You’ve reached the end of this series';
    }

    final viewPad = MediaQuery.viewPaddingOf(context);
    final leftPad = viewPad.left + 20;
    final rightPad = viewPad.right + 20;

    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.84),
        child: SafeArea(
          left: false,
          right: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Header + Quick Actions ──
              Padding(
                padding: EdgeInsets.fromLTRB(leftPad, 14, rightPad, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            heading,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            subheading,
                            style: TextStyle(
                              color: isAiring && !hasNext
                                  ? widget.accent
                                  : Colors.white70,
                              fontSize: 12.5,
                              fontWeight: isAiring && !hasNext
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        wp.replayCurrentEpisode();
                      },
                      icon: const Icon(Icons.replay_rounded, size: 17),
                      label: const Text(
                        'Replay',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.28),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (hasNext)
                      FilledButton.icon(
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          wp.playNextEpisode(context: context);
                        },
                        icon: const Icon(Icons.skip_next_rounded, size: 18),
                        label: Text(
                          epNum != null ? 'Episode ${epNum + 1}' : 'Next Ep',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: widget.accent,
                          foregroundColor: onAccent,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 9,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      )
                    else
                      FilledButton.icon(
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          widget.onExit();
                        },
                        icon: const Icon(Icons.arrow_back_rounded, size: 17),
                        label: const Text(
                          'Episodes',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: widget.accent,
                          foregroundColor: onAccent,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 9,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                  ],
                ),
              ),

                // ── Sequel / Recommendations Strip using AnimeCard ──
                if (!hasNext)
                  Expanded(
                    child: FutureBuilder<
                        ({
                          AnimeMedia? sequel,
                          List<AnimeMedia> recommendations,
                        })>(
                      future: _suggestionsFuture,
                      builder: (context, snap) {
                        final data = snap.data;
                        if (data == null ||
                            (data.sequel == null &&
                                data.recommendations.isEmpty)) {
                          return const SizedBox.shrink();
                        }

                        final items = <({AnimeMedia media, bool isSequel})>[
                          if (data.sequel != null)
                            (media: data.sequel!, isSequel: true),
                          for (final rec in data.recommendations)
                            (media: rec, isSequel: false),
                        ];

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 14),
                            Padding(
                              padding: EdgeInsets.only(
                                left: leftPad,
                                right: rightPad,
                              ),
                              child: Text(
                                isAiring
                                    ? 'WHILE YOU WAIT'
                                    : (data.sequel != null
                                          ? 'CONTINUE & MORE LIKE THIS'
                                          : 'MORE LIKE THIS'),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.65),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.9,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Expanded(
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  // Fit poster + 2-line title + subtitle cleanly inside landscape height.
                                  final textReserve =
                                      MediaQuery.textScalerOf(context).scale(54);
                                  final cardWidth = ((constraints.maxHeight -
                                              12 -
                                              textReserve) *
                                          kPosterAspect)
                                      .clamp(88.0, 124.0);

                                  return ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    physics: const BouncingScrollPhysics(),
                                    padding: EdgeInsets.fromLTRB(
                                      leftPad,
                                      0,
                                      rightPad,
                                      12,
                                    ),
                                    itemCount: items.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(width: 14),
                                    itemBuilder: (context, index) {
                                      final item = items[index];
                                      return Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          AnimeCard(
                                            anime: item.media,
                                            width: cardWidth,
                                            heroPrefix: 'player-end',
                                            onTap: () {
                                              HapticFeedback.selectionClick();
                                              widget.onOpenAnime(item.media);
                                            },
                                          ),
                                          if (item.isSequel)
                                            Positioned(
                                              top: 6,
                                              left: 6,
                                              child: IgnorePointer(
                                                child: Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 2.5,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: widget.accent,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          6,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    'NEXT SEASON',
                                                    style: TextStyle(
                                                      color: onAccent,
                                                      fontSize: 8.5,
                                                      fontWeight:
                                                          FontWeight.w900,
                                                      letterSpacing: 0.4,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      );
                                    },
                                  );
                                },
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
    );
  }
}
