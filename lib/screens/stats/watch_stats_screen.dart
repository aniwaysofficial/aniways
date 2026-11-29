import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import 'package:aniways/core/database/repositories/stats_repository.dart';
import 'package:aniways/core/responsive.dart';
import 'package:aniways/core/theme/genre_colors.dart';
import 'package:aniways/core/widgets/aniways_loading_indicator.dart';
import 'package:aniways/core/widgets/one_ui_scroll_view.dart';
import 'package:aniways/models/collection_status.dart';
import 'package:aniways/screens/details/anime_details_screen.dart';

/// Displays meaningful, visual watch statistics aggregated from active playback
/// time, episode completions, and library collections.
class WatchStatsScreen extends StatelessWidget {
  const WatchStatsScreen({super.key, this.embedded = false});

  /// True when shown inside the wide-screen settings split-view detail pane.
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final inset = pageInset(context);

    return Scaffold(
      body: StreamBuilder<WatchStatsSnapshot>(
        stream: StatsRepository.instance.watchStats(),
        builder: (context, snapshot) {
          final stats = snapshot.data;

          return OneUiScrollView(
            title: 'Watch Stats',
            showBackButton: !embedded,
            horizontalPadding: inset,
            bottomPadding: MediaQuery.viewPaddingOf(context).bottom + 32,
            children: [
              if (stats == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 80),
                  child: Center(
                    child: AniwaysLoadingIndicator(contained: true),
                  ),
                )
              else ...[
                _HeroMetricsGrid(stats: stats),
                const SizedBox(height: 16),
                _ActivityChartCard(history: stats.dailyHistory),
                const SizedBox(height: 16),
                _ConsistencyHeatmapCard(history: stats.dailyHistory),
                const SizedBox(height: 16),
                if (stats.topGenres.isNotEmpty) ...[
                  _TopGenresCard(genres: stats.topGenres),
                  const SizedBox(height: 16),
                ],
                _LibraryAndAudioCard(stats: stats),
                const SizedBox(height: 16),
                if (stats.topAnime.isNotEmpty)
                  _TopAnimeCard(items: stats.topAnime)
                else
                  _EmptyWatchCard(colorScheme: cs),
              ],
            ],
          );
        },
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// Formatting helpers
// ═════════════════════════════════════════════════════════════════════════════

String _formatDuration(Duration d, {bool compact = false}) {
  final totalMinutes = d.inMinutes;
  final totalSeconds = d.inSeconds;
  if (totalSeconds <= 0) return '0m';
  if (totalMinutes < 1) return '${totalSeconds}s';

  final days = d.inDays;
  final hours = d.inHours % 24;
  final mins = totalMinutes % 60;

  if (days > 0) {
    if (compact) return '${days}d ${hours}h';
    return hours > 0 ? '${days}d ${hours}h ${mins}m' : '${days}d ${mins}m';
  }
  if (d.inHours > 0) {
    if (compact && mins == 0) return '${d.inHours}h';
    return mins > 0 ? '${d.inHours}h ${mins}m' : '${d.inHours}h';
  }
  return '${totalMinutes}m';
}

String _formatShortDate(DateTime dt) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${months[dt.month - 1]} ${dt.day}';
}

String _formatWeekdayShort(DateTime dt) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return days[dt.weekday - 1];
}

// ═════════════════════════════════════════════════════════════════════════════
// Shared card container
// ═════════════════════════════════════════════════════════════════════════════

class _StatsCard extends StatelessWidget {
  const _StatsCard({required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.35),
          width: 1,
        ),
      ),
      padding: padding ?? const EdgeInsets.all(18),
      child: child,
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.title,
    this.trailing,
    this.accentColor,
  });

  final IconData icon;
  final String title;
  final Widget? trailing;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = accentColor ?? cs.primary;
    return Row(
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(icon, size: 17, color: color),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: cs.onSurface,
              letterSpacing: -0.2,
            ),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// 1. Hero Metrics Grid
// ═════════════════════════════════════════════════════════════════════════════

class _HeroMetricsGrid extends StatelessWidget {
  const _HeroMetricsGrid({required this.stats});

  final WatchStatsSnapshot stats;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final wow = stats.weekOverWeekChangePercent;
    final String weekSub;
    Color? weekBadgeColor;
    String? weekBadgeText;

    if (wow != null) {
      final rounded = wow.round();
      final sign = rounded >= 0 ? '+' : '';
      weekBadgeText = '$sign$rounded%';
      weekBadgeColor = rounded >= 0 ? Colors.green : cs.error;
      weekSub = 'vs last 7 days';
    } else {
      weekSub = stats.activeDaysCount > 0
          ? 'Avg ${_formatDuration(stats.averageDailyActiveTime)} / day'
          : 'Last 7 days';
    }

    final tiles = [
      _MetricTile(
        icon: Icons.schedule_rounded,
        accent: cs.primary,
        label: 'Total Watch Time',
        value: _formatDuration(stats.totalWatchTime),
        subtitle: stats.todayWatchTime > Duration.zero
            ? '${_formatDuration(stats.todayWatchTime)} today'
            : 'Active playback time',
      ),
      _MetricTile(
        icon: Icons.check_circle_outline_rounded,
        accent: cs.tertiary,
        label: 'Episodes Watched',
        value: '${stats.completedEpisodesCount}',
        subtitle:
            '${stats.startedAnimeCount} ${stats.startedAnimeCount == 1 ? 'series' : 'series'} started',
      ),
      _MetricTile(
        icon: Icons.local_fire_department_rounded,
        accent: Colors.deepOrange,
        label: 'Watch Streak',
        value:
            '${stats.currentStreakDays} ${stats.currentStreakDays == 1 ? 'day' : 'days'}',
        subtitle: 'Best: ${stats.longestStreakDays}d · ${stats.activeDaysCount} active',
      ),
      _MetricTile(
        icon: Icons.trending_up_rounded,
        accent: cs.secondary,
        label: 'This Week',
        value: _formatDuration(stats.weekWatchTime),
        subtitle: weekSub,
        badgeText: weekBadgeText,
        badgeColor: weekBadgeColor,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 680 ? 4 : 2;
        const spacing = 10.0;
        final itemWidth = (constraints.maxWidth - spacing * (cols - 1)) / cols;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: tiles
              .map((t) => SizedBox(width: itemWidth, child: t))
              .toList(),
        );
      },
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.icon,
    required this.accent,
    required this.label,
    required this.value,
    required this.subtitle,
    this.badgeText,
    this.badgeColor,
  });

  final IconData icon;
  final Color accent;
  final String label;
  final String value;
  final String subtitle;
  final String? badgeText;
  final Color? badgeColor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return _StatsCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 17, color: accent),
              ),
              const Spacer(),
              if (badgeText != null && badgeColor != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: badgeColor!.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badgeText!,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: badgeColor,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: cs.onSurface,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              color: cs.onSurfaceVariant.withValues(alpha: 0.78),
            ),
          ),
        ],
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// 2. Daily Activity Bar Chart (7D / 30D)
// ═════════════════════════════════════════════════════════════════════════════

class _ActivityChartCard extends StatefulWidget {
  const _ActivityChartCard({required this.history});

  final List<DailyActivityPoint> history;

  @override
  State<_ActivityChartCard> createState() => _ActivityChartCardState();
}

class _ActivityChartCardState extends State<_ActivityChartCard> {
  int _daysWindow = 7;
  int? _selectedIndex;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final slice = widget.history.length >= _daysWindow
        ? widget.history.sublist(widget.history.length - _daysWindow)
        : widget.history;

    final maxMs = slice.fold<int>(
      0,
      (m, p) => math.max(m, p.duration.inMilliseconds),
    );
    final totalWindowMs = slice.fold<int>(
      0,
      (sum, p) => sum + p.duration.inMilliseconds,
    );
    final avgMs = slice.isNotEmpty ? totalWindowMs / slice.length : 0.0;

    final selectedPoint =
        (_selectedIndex != null && _selectedIndex! < slice.length)
            ? slice[_selectedIndex!]
            : null;

    return _StatsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeader(
            icon: Icons.bar_chart_rounded,
            title: 'Watch Activity',
            trailing: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 7, label: Text('7D')),
                ButtonSegment(value: 30, label: Text('30D')),
              ],
              selected: {_daysWindow},
              showSelectedIcon: false,
              style: ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: WidgetStatePropertyAll(
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
              onSelectionChanged: (val) {
                HapticFeedback.selectionClick();
                setState(() {
                  _daysWindow = val.first;
                  _selectedIndex = null;
                });
              },
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                selectedPoint != null
                    ? '${_formatShortDate(selectedPoint.date)}: ${_formatDuration(selectedPoint.duration)}'
                    : 'Total: ${_formatDuration(Duration(milliseconds: totalWindowMs))}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: selectedPoint != null ? cs.primary : cs.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              if (maxMs > 0)
                Text(
                  'Peak ${_formatDuration(Duration(milliseconds: maxMs), compact: true)}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: cs.onSurfaceVariant.withValues(alpha: 0.8),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 148,
            child: maxMs == 0
                ? Center(
                    child: Text(
                      'No watch time recorded in the last $_daysWindow days',
                      style: TextStyle(
                        fontSize: 13,
                        color: cs.onSurfaceVariant.withValues(alpha: 0.8),
                      ),
                    ),
                  )
                : Stack(
                    children: [
                      if (avgMs > 0)
                        Positioned.fill(
                          bottom: 24,
                          child: CustomPaint(
                            painter: _DashedLinePainter(
                              fractionFromBottom: (avgMs / maxMs).clamp(
                                0.05,
                                0.95,
                              ),
                              color: cs.outline.withValues(alpha: 0.35),
                            ),
                          ),
                        ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: List.generate(slice.length, (i) {
                          final point = slice[i];
                          final frac = maxMs > 0
                              ? (point.duration.inMilliseconds / maxMs)
                                  .clamp(0.0, 1.0)
                              : 0.0;
                          final isSelected = _selectedIndex == i;
                          final isToday = i == slice.length - 1;
                          final showLabel = _daysWindow == 7 ||
                              i == 0 ||
                              i == slice.length - 1 ||
                              i % 7 == 0;

                          return Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  _selectedIndex =
                                      _selectedIndex == i ? null : i;
                                });
                              },
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.bottomCenter,
                                      child: Padding(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: _daysWindow == 7 ? 6 : 1.5,
                                        ),
                                        child: AnimatedContainer(
                                          duration: const Duration(
                                            milliseconds: 220,
                                          ),
                                          curve: Curves.easeOutCubic,
                                          width: double.infinity,
                                          height: point.duration > Duration.zero
                                              ? math.max(6, 114 * frac)
                                              : 3,
                                          decoration: BoxDecoration(
                                            color: point.duration == Duration.zero
                                                ? cs.surfaceContainerHighest
                                                : (isSelected || isToday
                                                      ? cs.primary
                                                      : cs.primary.withValues(
                                                          alpha: 0.55,
                                                        )),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  SizedBox(
                                    height: 16,
                                    child: showLabel
                                        ? Text(
                                            _daysWindow == 7
                                                ? _formatWeekdayShort(
                                                    point.date,
                                                  )
                                                : '${point.date.day}',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: isToday || isSelected
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: isToday || isSelected
                                                  ? cs.primary
                                                  : cs.onSurfaceVariant,
                                            ),
                                          )
                                        : const SizedBox.shrink(),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _DashedLinePainter extends CustomPainter {
  const _DashedLinePainter({
    required this.fractionFromBottom,
    required this.color,
  });

  final double fractionFromBottom;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height * (1.0 - fractionFromBottom);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    const dashWidth = 5.0;
    const dashGap = 4.0;
    double x = 0;
    while (x < size.width) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + dashWidth, size.width), y),
        paint,
      );
      x += dashWidth + dashGap;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter oldDelegate) =>
      oldDelegate.fractionFromBottom != fractionFromBottom ||
      oldDelegate.color != color;
}

// ═════════════════════════════════════════════════════════════════════════════
// 3. 16-Week Consistency Heatmap
// ═════════════════════════════════════════════════════════════════════════════

class _ConsistencyHeatmapCard extends StatefulWidget {
  const _ConsistencyHeatmapCard({required this.history});

  final List<DailyActivityPoint> history;

  @override
  State<_ConsistencyHeatmapCard> createState() =>
      _ConsistencyHeatmapCardState();
}

class _ConsistencyHeatmapCardState extends State<_ConsistencyHeatmapCard> {
  DailyActivityPoint? _selected;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final history = widget.history;
    if (history.isEmpty) return const SizedBox.shrink();

    // Align grid to Monday -> Sunday across 16 complete week columns so no row
    // is shifted by leading padding; only future days in the current week
    // (bottom of the last column) remain empty.
    const weekCount = 16;
    final lastDate = history.last.date;
    final thisMonday = lastDate.subtract(Duration(days: lastDate.weekday - 1));
    final gridStart = thisMonday.subtract(
      const Duration(days: (weekCount - 1) * 7),
    );
    final byDateKey = <String, DailyActivityPoint>{
      for (final p in history) p.dateKey: p,
    };
    final cells = List<DailyActivityPoint?>.generate(weekCount * 7, (idx) {
      final d = gridStart.add(Duration(days: idx));
      if (d.isAfter(lastDate)) return null;
      final key =
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      return byDateKey[key] ??
          DailyActivityPoint(date: d, dateKey: key, duration: Duration.zero);
    });

    final maxMs = history.fold<int>(
      0,
      (m, p) => math.max(m, p.duration.inMilliseconds),
    );

    Color cellColor(DailyActivityPoint? p) {
      if (p == null) return Colors.transparent;
      final ms = p.duration.inMilliseconds;
      if (ms <= 0 || maxMs <= 0) return cs.surfaceContainerHighest;
      final ratio = ms / maxMs;
      if (ratio < 0.25) return cs.primary.withValues(alpha: 0.28);
      if (ratio < 0.55) return cs.primary.withValues(alpha: 0.52);
      if (ratio < 0.80) return cs.primary.withValues(alpha: 0.78);
      return cs.primary;
    }

    return _StatsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeader(
            icon: Icons.calendar_month_rounded,
            title: 'Consistency',
            accentColor: cs.tertiary,
            trailing: Text(
              _selected != null
                  ? '${_formatShortDate(_selected!.date)} · ${_formatDuration(_selected!.duration)}'
                  : 'Last 16 weeks',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: _selected != null ? cs.primary : cs.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              const gap = 4.0;
              final cellSize =
                  ((constraints.maxWidth - gap * (weekCount - 1)) / weekCount)
                      .clamp(10.0, 20.0);

              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                reverse: true,
                child: Row(
                  children: List.generate(weekCount, (w) {
                    return Padding(
                      padding: EdgeInsets.only(
                        right: w == weekCount - 1 ? 0 : gap,
                      ),
                      child: Column(
                        children: List.generate(7, (d) {
                          final idx = w * 7 + d;
                          final point = idx < cells.length ? cells[idx] : null;
                          final isSelected =
                              point != null &&
                              _selected?.dateKey == point.dateKey;

                          return Padding(
                            padding: EdgeInsets.only(bottom: d == 6 ? 0 : gap),
                            child: GestureDetector(
                              onTap: point == null
                                  ? null
                                  : () {
                                      HapticFeedback.selectionClick();
                                      setState(() {
                                        _selected =
                                            isSelected ? null : point;
                                      });
                                    },
                              child: Container(
                                width: cellSize,
                                height: cellSize,
                                decoration: BoxDecoration(
                                  color: cellColor(point),
                                  borderRadius: BorderRadius.circular(3.5),
                                  border: isSelected
                                      ? Border.all(
                                          color: cs.onSurface,
                                          width: 1.5,
                                        )
                                      : null,
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    );
                  }),
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                'Less',
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
              const SizedBox(width: 6),
              for (final alpha in [0.0, 0.28, 0.52, 0.78, 1.0])
                Container(
                  width: 11,
                  height: 11,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    color: alpha == 0.0
                        ? cs.surfaceContainerHighest
                        : cs.primary.withValues(alpha: alpha),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              const SizedBox(width: 6),
              Text(
                'More',
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// 4. Top Genres (Weighted by Watch Time)
// ═════════════════════════════════════════════════════════════════════════════

class _TopGenresCard extends StatelessWidget {
  const _TopGenresCard({required this.genres});

  final List<GenreStat> genres;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return _StatsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionHeader(
            icon: Icons.category_rounded,
            title: 'Top Genres',
          ),
          const SizedBox(height: 14),
          for (int i = 0; i < genres.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            _GenreRow(stat: genres[i], colorScheme: cs),
          ],
        ],
      ),
    );
  }
}

class _GenreRow extends StatelessWidget {
  const _GenreRow({required this.stat, required this.colorScheme});

  final GenreStat stat;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    final color = genreColor(stat.genre);
    final pct = (stat.share * 100).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(genreIcon(stat.genre), size: 16, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                stat.genre,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
            ),
            Text(
              stat.watchTime > Duration.zero
                  ? '${_formatDuration(stat.watchTime, compact: true)} · $pct%'
                  : '${stat.animeCount} ${stat.animeCount == 1 ? 'show' : 'shows'} · $pct%',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        M3EProgressIndicator.linear(
          value: stat.share.clamp(0.02, 1.0),
          linearSize: M3EProgressIndicatorSize.s,
          strokeWidth: 6,
          trackStrokeWidth: 6,
          color: color,
          trackColor: colorScheme.surfaceContainerHighest,
        ),
      ],
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// 5. Library Status, Sub vs Dub & Format Breakdown
// ═════════════════════════════════════════════════════════════════════════════

class _LibraryAndAudioCard extends StatelessWidget {
  const _LibraryAndAudioCard({required this.stats});

  final WatchStatsSnapshot stats;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final totalStatusItems = CollectionStatus.watchStatuses.fold<int>(
      0,
      (sum, s) => sum + (stats.libraryStatusCounts[s.id] ?? 0),
    );
    final favCount =
        stats.libraryStatusCounts[CollectionStatus.favorites.id] ?? 0;

    final audioTotalMs =
        stats.subWatchTime.inMilliseconds + stats.dubWatchTime.inMilliseconds;
    final subFrac = audioTotalMs > 0
        ? stats.subWatchTime.inMilliseconds / audioTotalMs
        : 0.0;

    final sortedFormats = stats.formatCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return _StatsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeader(
            icon: Icons.collections_bookmark_rounded,
            title: 'Library & Preferences',
            accentColor: cs.secondary,
            trailing: stats.averageScore != null
                ? Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'Avg ${stats.averageScore!.round()}%',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: cs.onPrimaryContainer,
                      ),
                    ),
                  )
                : null,
          ),
          const SizedBox(height: 14),
          if (totalStatusItems > 0) ...[
            SizedBox(
              height: 7,
              child: Builder(
                builder: (context) {
                  final activeStatuses = [
                    for (final status in CollectionStatus.watchStatuses)
                      if ((stats.libraryStatusCounts[status.id] ?? 0) > 0)
                        status,
                  ];
                  return Row(
                    children: [
                      for (int i = 0; i < activeStatuses.length; i++)
                        Expanded(
                          flex: stats.libraryStatusCounts[activeStatuses[i].id]!,
                          child: Container(
                            margin: EdgeInsets.only(left: i > 0 ? 4 : 0),
                            decoration: BoxDecoration(
                              color: activeStatuses[i].color,
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                for (final status in CollectionStatus.watchStatuses)
                  _StatusLegendItem(
                    label: status.label,
                    count: stats.libraryStatusCounts[status.id] ?? 0,
                    color: status.color,
                  ),
                if (favCount > 0)
                  _StatusLegendItem(
                    label: 'Favorites',
                    count: favCount,
                    color: CollectionStatus.favorites.color,
                  ),
              ],
            ),
          ] else
            Text(
              'No anime in your library lists yet.',
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
            ),
          if (audioTotalMs > 0) ...[
            const SizedBox(height: 18),
            Divider(color: cs.outlineVariant.withValues(alpha: 0.35), height: 1),
            const SizedBox(height: 14),
            Row(
              children: [
                Text(
                  'Sub ${(subFrac * 100).round()}%',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: cs.primary,
                  ),
                ),
                const Spacer(),
                Text(
                  'Dub ${((1.0 - subFrac) * 100).round()}%',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: cs.tertiary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            M3EProgressIndicator.linear(
              value: subFrac.clamp(0.0, 1.0),
              linearSize: M3EProgressIndicatorSize.m,
              strokeWidth: 7,
              trackStrokeWidth: 7,
              color: cs.primary,
              trackColor: cs.tertiary,
            ),
          ],
          if (sortedFormats.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: sortedFormats.map((entry) {
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${entry.key.replaceAll('_', ' ')} · ${entry.value}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusLegendItem extends StatelessWidget {
  const _StatusLegendItem({
    required this.label,
    required this.count,
    required this.color,
  });

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          '$label ($count)',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: cs.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// 6. Most Watched Anime
// ═════════════════════════════════════════════════════════════════════════════

class _TopAnimeCard extends StatelessWidget {
  const _TopAnimeCard({required this.items});

  final List<TopWatchedAnime> items;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final maxMs = items.fold<int>(
      0,
      (m, e) => math.max(m, e.watchTime.inMilliseconds),
    );

    return _StatsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionHeader(
            icon: Icons.emoji_events_rounded,
            title: 'Most Watched',
            accentColor: Colors.amber,
          ),
          const SizedBox(height: 12),
          for (int i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            _TopAnimeRow(
              rank: i + 1,
              item: items[i],
              maxMs: maxMs,
              colorScheme: cs,
            ),
          ],
        ],
      ),
    );
  }
}

class _TopAnimeRow extends StatelessWidget {
  const _TopAnimeRow({
    required this.rank,
    required this.item,
    required this.maxMs,
    required this.colorScheme,
  });

  final int rank;
  final TopWatchedAnime item;
  final int maxMs;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    final frac = maxMs > 0
        ? (item.watchTime.inMilliseconds / maxMs).clamp(0.04, 1.0)
        : 0.0;

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute(
            builder: (_) => AnimeDetailsScreen(anime: item.anime),
          ),
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Row(
          children: [
            SizedBox(
              width: 22,
              child: Text(
                '#$rank',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: rank <= 3
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: item.anime.coverUrl != null
                  ? CachedNetworkImage(
                      imageUrl: item.anime.coverUrl!,
                      width: 38,
                      height: 52,
                      fit: BoxFit.cover,
                    )
                  : Container(
                      width: 38,
                      height: 52,
                      color: colorScheme.surfaceContainerHighest,
                      child: const Icon(Icons.movie_outlined, size: 18),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.anime.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    item.watchTime > Duration.zero
                        ? '${_formatDuration(item.watchTime)} · ${item.episodesCompleted} ep'
                        : '${item.episodesCompleted} episodes completed',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (maxMs > 0) ...[
                    const SizedBox(height: 5),
                    M3EProgressIndicator.linear(
                      value: frac,
                      linearSize: M3EProgressIndicatorSize.s,
                      strokeWidth: 5,
                      trackStrokeWidth: 5,
                      color: colorScheme.primary,
                      trackColor: colorScheme.surfaceContainerHighest,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyWatchCard extends StatelessWidget {
  const _EmptyWatchCard({required this.colorScheme});

  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    return _StatsCard(
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              Icons.play_circle_outline_rounded,
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Start watching to build your stats',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Active playback time, streaks, top genres, and series rankings will appear here as you watch.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

