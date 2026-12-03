import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import 'package:aniways/core/database/repositories/download_repository.dart';
import 'package:aniways/core/responsive.dart';
import 'package:aniways/core/services/download_manager.dart';
import 'package:aniways/core/storage/shared_preferences_service.dart';
import 'package:aniways/core/widgets/one_ui_bottom_sheet.dart';
import 'package:aniways/core/widgets/one_ui_scroll_view.dart';
import 'package:aniways/models/playback_preference_options.dart';
import 'package:aniways/navigation/main_navigation.dart' show MainNavigation;
import 'package:aniways/screens/details/anime_details_screen.dart';
import 'package:aniways/screens/settings/settings_components.dart';

/// Displays active download queue, completed offline episodes grouped by
/// anime, storage usage, and download preferences.
class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key, this.embedded = false});

  final bool embedded;

  static String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    final mb = bytes / (1024 * 1024);
    if (mb >= 1024) {
      return '${(mb / 1024).toStringAsFixed(2)} GB';
    }
    if (mb < 1) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${mb.toStringAsFixed(1)} MB';
  }

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.embedded) {
        MainNavigation.embeddedDownloadsOpen.value = true;
      } else {
        MainNavigation.downloadsScreenDepth.value++;
      }
    });
  }

  @override
  void dispose() {
    final wasEmbedded = widget.embedded;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (wasEmbedded) {
        MainNavigation.embeddedDownloadsOpen.value = false;
      } else {
        final next = MainNavigation.downloadsScreenDepth.value - 1;
        MainNavigation.downloadsScreenDepth.value = next < 0 ? 0 : next;
      }
    });
    super.dispose();
  }

  void _openDownloadSettings(BuildContext context) {
    HapticFeedback.selectionClick();
    final prefs = SharedPreferencesService();
    showOneUiBottomSheet<void>(
      context: context,
      useRootNavigator: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final cs = Theme.of(ctx).colorScheme;
            final downloadQualities = PlaybackQuality.all
                .where((q) => q.value != 'auto')
                .toList();
            final quality = prefs.downloadQuality == 'auto'
                ? '1080p'
                : prefs.downloadQuality;
            final qualityOption = downloadQualities.firstWhere(
              (q) => q.value == quality,
              orElse: () => downloadQualities.first,
            );
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const OneUiDragHandle(margin: EdgeInsets.only(bottom: 14)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        'Download Settings',
                        style: Theme.of(ctx).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(height: 14),
                    SettingsSwitchTile(
                      icon: Icons.wifi_rounded,
                      color: cs.primary,
                      title: 'Wi-Fi only',
                      subtitle: 'Pause downloads when on mobile data',
                      value: prefs.downloadWifiOnly,
                      isFirst: true,
                      isLast: false,
                      onChanged: (v) async {
                        await prefs.setDownloadWifiOnly(v);
                        setSheetState(() {});
                      },
                    ),
                    const SizedBox(height: 2),
                    SettingsSelectorTile<String>(
                      icon: qualityOption.icon,
                      color: cs.secondary,
                      title: 'Default Quality',
                      subtitle: PlaybackQuality.format(quality),
                      currentValue: quality,
                      options: [
                        for (final q in downloadQualities)
                          SettingsOption(q.value, q.title, q.subtitle),
                      ],
                      isFirst: false,
                      isLast: true,
                      onSelected: (val) async {
                        await prefs.setDownloadQuality(val);
                        setSheetState(() {});
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<bool> _confirmDestructiveSheet(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'Delete',
  }) async {
    final confirmed = await showOneUiBottomSheet<bool>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const OneUiDragHandle(margin: EdgeInsets.only(bottom: 14)),
                Text(
                  title,
                  style: Theme.of(ctx).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  style: Theme.of(ctx).textTheme.bodyMedium
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(ctx).pop(false),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: cs.error,
                          foregroundColor: cs.onError,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () => Navigator.of(ctx).pop(true),
                        child: Text(confirmLabel),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    return confirmed == true;
  }

  Future<void> _confirmDeleteAnime(
    BuildContext context,
    int animeId,
    String title,
  ) async {
    final confirmed = await _confirmDestructiveSheet(
      context,
      title: 'Remove offline episodes?',
      message: 'Delete all downloaded episodes for "$title"?',
    );
    if (confirmed) {
      await DownloadManager.instance.deleteAnimeDownloads(animeId);
    }
  }

  Future<void> _confirmClearQueue(
    BuildContext context,
    List<DownloadItem> active,
  ) async {
    final confirmed = await _confirmDestructiveSheet(
      context,
      title: 'Clear download queue?',
      message:
          'Cancel and remove all ${active.length} queued, paused, or failed ${active.length == 1 ? 'download' : 'downloads'}?',
      confirmLabel: 'Clear',
    );
    if (confirmed) {
      await DownloadManager.instance.clearQueue(active);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final inset = pageInset(context);

    return StreamBuilder<List<DownloadItem>>(
      stream: DownloadRepository.instance.watchAllDownloads(),
      builder: (context, snapshot) {
        final items = snapshot.data ?? const <DownloadItem>[];
        final queueOrder = DownloadManager.instance.queuedKeys;
        int statusRank(String status) => switch (status) {
          DownloadStatus.downloading => 0,
          DownloadStatus.queued => 1,
          DownloadStatus.paused => 2,
          DownloadStatus.failed => 3,
          _ => 4,
        };
        final active =
            items
                .where((i) => i.episode.status != DownloadStatus.completed)
                .toList()
              ..sort((a, b) {
                final rankCmp = statusRank(a.episode.status)
                    .compareTo(statusRank(b.episode.status));
                if (rankCmp != 0) return rankCmp;
                if (a.episode.status == DownloadStatus.queued) {
                  final ka = DownloadManager.taskKey(
                    a.anime.id,
                    a.episode.episodeNumber,
                    a.episode.audio,
                  );
                  final kb = DownloadManager.taskKey(
                    b.anime.id,
                    b.episode.episodeNumber,
                    b.episode.audio,
                  );
                  final ia = queueOrder.indexOf(ka);
                  final ib = queueOrder.indexOf(kb);
                  if (ia != -1 && ib != -1 && ia != ib) {
                    return ia.compareTo(ib);
                  }
                }
                final createdCmp = a.episode.createdAt.compareTo(
                  b.episode.createdAt,
                );
                if (createdCmp != 0) return createdCmp;
                return a.episode.episodeNumber.compareTo(
                  b.episode.episodeNumber,
                );
              });
        final completed = items
            .where((i) => i.episode.status == DownloadStatus.completed)
            .toList();

        final groupedCompleted = <int, List<DownloadItem>>{};
        int totalBytes = 0;
        for (final item in completed) {
          groupedCompleted.putIfAbsent(item.anime.id, () => []).add(item);
          totalBytes += item.episode.downloadedBytes;
        }
        final uniqueEpisodeCount = groupedCompleted.values.fold<int>(
          0,
          (sum, list) =>
              sum + list.map((i) => i.episode.episodeNumber).toSet().length,
        );

        final hasRunning = active.any(
          (i) =>
              i.episode.status == DownloadStatus.downloading ||
              i.episode.status == DownloadStatus.queued,
        );
        final hasResumable = active.any(
          (i) =>
              i.episode.status == DownloadStatus.paused ||
              i.episode.status == DownloadStatus.failed,
        );

        Widget? fab;
        if (hasRunning) {
          fab = FloatingActionButton.extended(
            onPressed: () {
              HapticFeedback.lightImpact();
              DownloadManager.instance.pauseAllDownloads(active);
            },
            icon: const Icon(Icons.pause_rounded),
            label: const Text('Pause all'),
          );
        } else if (hasResumable) {
          fab = FloatingActionButton.extended(
            onPressed: () {
              HapticFeedback.lightImpact();
              DownloadManager.instance.resumeAllDownloads(active);
            },
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Resume all'),
          );
        }

        return Scaffold(
          floatingActionButton: fab,
          body: OneUiScrollView(
            title: 'Downloads',
            showBackButton: !widget.embedded,
            horizontalPadding: inset,
            bottomPadding:
                MediaQuery.viewPaddingOf(context).bottom +
                (fab != null ? 92 : 32),
            actions: [
              IconButton(
                icon: const Icon(Icons.tune_rounded),
                tooltip: 'Download settings',
                onPressed: () => _openDownloadSettings(context),
              ),
            ],
            children: [
              _StorageSummaryCard(
                animeCount: groupedCompleted.length,
                episodeCount: uniqueEpisodeCount,
                activeCount: active.length,
                storageText: DownloadsScreen._formatBytes(totalBytes),
                totalBytes: totalBytes,
                animeBytes: [
                  for (final entry in groupedCompleted.entries)
                    entry.value.fold<int>(
                      0,
                      (s, e) => s + e.episode.downloadedBytes,
                    ),
                ]..sort((a, b) => b.compareTo(a)),
              ),
              const SizedBox(height: 18),
              if (active.isNotEmpty) ...[
                _GroupHeader(
                  title: 'Queue (${active.length})',
                  color: cs.primary,
                  trailing: TextButton.icon(
                    onPressed: () => _confirmClearQueue(context, active),
                    style: TextButton.styleFrom(
                      foregroundColor: cs.error,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    icon: const Icon(Icons.clear_all_rounded, size: 17),
                    label: const Text(
                      'Clear queue',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                ...() {
                  final downloadingItems = active
                      .where(
                        (i) => i.episode.status == DownloadStatus.downloading,
                      )
                      .toList();
                  final waitingItems = active
                      .where(
                        (i) => i.episode.status != DownloadStatus.downloading,
                      )
                      .toList();
                  // Keep the top queue item in the spotlight card even when
                  // paused/waiting so pausing doesn't collapse card size.
                  final spotlightItems = downloadingItems.isNotEmpty
                      ? downloadingItems
                      : <DownloadItem>[waitingItems.first];
                  final groupedWaiting = downloadingItems.isNotEmpty
                      ? waitingItems
                      : waitingItems.skip(1).toList();
                  return <Widget>[
                    for (final item in spotlightItems) ...[
                      _ActiveDownloadTile(
                        key: ValueKey(
                          DownloadManager.taskKey(
                            item.anime.id,
                            item.episode.episodeNumber,
                            item.episode.audio,
                          ),
                        ),
                        item: item,
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (groupedWaiting.isNotEmpty) ...[
                      Container(
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: cs.outlineVariant.withValues(alpha: 0.35),
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            for (int i = 0; i < groupedWaiting.length; i++) ...[
                              if (i > 0)
                                Divider(
                                  height: 1,
                                  indent: 14,
                                  endIndent: 14,
                                  color: cs.outlineVariant.withValues(
                                    alpha: 0.2,
                                  ),
                                ),
                              _CompactQueueRow(
                                key: ValueKey(
                                  DownloadManager.taskKey(
                                    groupedWaiting[i].anime.id,
                                    groupedWaiting[i].episode.episodeNumber,
                                    groupedWaiting[i].episode.audio,
                                  ),
                                ),
                                item: groupedWaiting[i],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ];
                }(),
                const SizedBox(height: 12),
              ],
              if (groupedCompleted.isNotEmpty) ...[
                _GroupHeader(
                  title: 'Offline Library (${groupedCompleted.length})',
                  color: cs.primary,
                ),
                const SizedBox(height: 8),
                for (final entry in groupedCompleted.entries) ...[
                  _OfflineAnimeCard(
                    items: entry.value,
                    sizeText: DownloadsScreen._formatBytes(
                      entry.value.fold<int>(
                        0,
                        (s, e) => s + e.episode.downloadedBytes,
                      ),
                    ),
                    onOpen: () {
                      Navigator.of(context, rootNavigator: true).push(
                        MaterialPageRoute(
                          builder: (_) => AnimeDetailsScreen(
                            anime: entry.value.first.anime,
                            initialTab: 1,
                          ),
                        ),
                      );
                    },
                    onDeleteAll: () => _confirmDeleteAnime(
                      context,
                      entry.key,
                      entry.value.first.anime.title,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
              ] else if (active.isEmpty)
                _EmptyDownloadsView(colorScheme: cs),
            ],
          ),
        );
      },
    );
  }
}

class _StorageSummaryCard extends StatelessWidget {
  const _StorageSummaryCard({
    required this.animeCount,
    required this.episodeCount,
    required this.activeCount,
    required this.storageText,
    required this.totalBytes,
    required this.animeBytes,
  });

  final int animeCount;
  final int episodeCount;
  final int activeCount;
  final String storageText;
  final int totalBytes;
  final List<int> animeBytes;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseHsl = HSLColor.fromColor(cs.primary);
    final sat = baseHsl.saturation.clamp(0.62, 0.82);
    final light = isDark ? 0.66 : 0.48;
    final segmentColors = <Color>[
      cs.primary,
      for (final hueOffset in const [
        145.0,
        42.0,
        212.0,
        285.0,
        102.0,
        18.0,
        325.0,
      ])
        HSLColor.fromAHSL(
          1.0,
          (baseHsl.hue + hueOffset) % 360.0,
          sat,
          light,
        ).toColor(),
    ];

    Widget statPill(IconData icon, String label, {Color? tint}) {
      final fg = tint ?? cs.onSurfaceVariant;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: (tint ?? cs.onSurfaceVariant).withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13.5, color: fg),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.35)),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SPACE USED',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.9,
                        color: cs.primary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      storageText,
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.5,
                        color: cs.onSurface,
                        height: 1.1,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.sd_storage_rounded,
                  color: cs.onPrimaryContainer,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              statPill(Icons.movie_outlined, '$animeCount anime'),
              statPill(
                Icons.video_library_outlined,
                '$episodeCount ${episodeCount == 1 ? 'episode' : 'episodes'}',
              ),
              if (activeCount > 0)
                statPill(
                  Icons.downloading_rounded,
                  '$activeCount queued',
                  tint: cs.primary,
                ),
            ],
          ),
          if (totalBytes > 0 && animeBytes.isNotEmpty) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: SizedBox(
                height: 6,
                child: Row(
                  children: [
                    for (int i = 0; i < animeBytes.length; i++)
                      if (animeBytes[i] > 0)
                        Expanded(
                          flex: animeBytes[i],
                          child: Container(
                            margin: EdgeInsets.only(left: i == 0 ? 0 : 1.5),
                            color: segmentColors[i % segmentColors.length],
                          ),
                        ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.title, required this.color, this.trailing});

  final String title;
  final Color color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          if (trailing != null) ...[const Spacer(), trailing!],
        ],
      ),
    );
  }
}

class _ActiveDownloadTile extends StatelessWidget {
  const _ActiveDownloadTile({super.key, required this.item});

  final DownloadItem item;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ep = item.episode;
    final key = DownloadManager.taskKey(
      item.anime.id,
      ep.episodeNumber,
      ep.audio,
    );
    final dm = DownloadManager.instance;
    final isDownloading = ep.status == DownloadStatus.downloading;
    final isPaused = ep.status == DownloadStatus.paused;
    final isFailed = ep.status == DownloadStatus.failed;

    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.35)),
      ),
      padding: const EdgeInsets.all(12),
      child: ValueListenableBuilder<Map<String, double>>(
        valueListenable: dm.progressNotifier,
        builder: (context, map, _) {
          final frac = map[key] ?? item.progress;
          final pct = (frac * 100).round();

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: item.anime.coverUrl != null
                        ? CachedNetworkImage(
                            imageUrl: item.anime.coverUrl!,
                            width: 40,
                            height: 54,
                            fit: BoxFit.cover,
                            fadeInDuration: Duration.zero,
                            useOldImageOnUrlChange: true,
                          )
                        : Container(
                            width: 40,
                            height: 54,
                            color: cs.surfaceContainerHighest,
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
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Episode ${ep.episodeNumber} (${DownloadManager.instance.formatEpisodeAudioLabel(ep)})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          () {
                            if (isFailed) {
                              return ep.errorMessage ?? 'Failed';
                            } else if (isPaused) {
                              final hasPct = pct > 0 || ep.downloadedBytes > 0;
                              final label =
                                  (ep.errorMessage != null &&
                                      ep.errorMessage!.isNotEmpty)
                                  ? ep.errorMessage!
                                  : 'Paused';
                              return hasPct ? '$label · $pct%' : label;
                            } else if (isDownloading) {
                              final dlMb = DownloadsScreen._formatBytes(
                                ep.downloadedBytes,
                              );
                              final totMb = ep.totalBytes > 0
                                  ? ' / ~${DownloadsScreen._formatBytes(ep.totalBytes)}'
                                  : '';
                              return '$dlMb$totMb · $pct%';
                            } else {
                              return 'Queued';
                            }
                          }(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: isFailed
                                ? cs.error
                                : (isDownloading
                                      ? cs.primary
                                      : cs.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isDownloading)
                    IconButton(
                      icon: const Icon(Icons.pause_rounded),
                      tooltip: 'Pause',
                      onPressed: () => dm.pauseDownload(
                        item.anime.id,
                        ep.episodeNumber,
                        ep.audio,
                      ),
                    )
                  else if (ep.status == DownloadStatus.queued)
                    IconButton(
                      icon: const Icon(Icons.play_arrow_rounded),
                      tooltip: 'Download next',
                      onPressed: () => dm.prioritizeQueuedDownload(item),
                    )
                  else
                    IconButton(
                      icon: const Icon(Icons.play_arrow_rounded),
                      tooltip: isFailed ? 'Retry' : 'Resume',
                      onPressed: () => dm.resumeDownload(item),
                    ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: cs.error),
                    tooltip: 'Cancel & delete',
                    onPressed: () => dm.cancelAndDeleteDownload(
                      item.anime.id,
                      ep.episodeNumber,
                      ep.audio,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 12,
                child: Center(
                  child: isDownloading
                      ? M3EProgressIndicator.linearWavy(
                          value: frac,
                          linearSize: M3EProgressIndicatorSize.s,
                          strokeWidth: 4,
                          trackStrokeWidth: 4,
                          color: cs.primary,
                          trackColor: cs.outlineVariant.withValues(alpha: 0.25),
                        )
                      : M3EProgressIndicator.linear(
                          value: frac,
                          linearSize: M3EProgressIndicatorSize.s,
                          strokeWidth: 4,
                          trackStrokeWidth: 4,
                          color: isFailed ? cs.error : cs.outline,
                          trackColor: cs.outlineVariant.withValues(alpha: 0.25),
                        ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CompactQueueRow extends StatelessWidget {
  const _CompactQueueRow({super.key, required this.item});

  final DownloadItem item;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ep = item.episode;
    final key = DownloadManager.taskKey(
      item.anime.id,
      ep.episodeNumber,
      ep.audio,
    );
    final dm = DownloadManager.instance;
    final isPaused = ep.status == DownloadStatus.paused;
    final isFailed = ep.status == DownloadStatus.failed;
    final isQueued = ep.status == DownloadStatus.queued;

    return ValueListenableBuilder<Map<String, double>>(
      valueListenable: dm.progressNotifier,
      builder: (context, map, _) {
        final frac = map[key] ?? item.progress;
        final pct = (frac * 100).round();
        final String statusText;
        if (isFailed) {
          statusText = ep.errorMessage ?? 'Failed';
        } else if (isPaused) {
          final hasPct = pct > 0 || ep.downloadedBytes > 0;
          final label = (ep.errorMessage != null && ep.errorMessage!.isNotEmpty)
              ? ep.errorMessage!
              : 'Paused';
          statusText = hasPct ? '$label ($pct%)' : label;
        } else {
          statusText = 'Queued';
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${item.anime.title} · EP ${ep.episodeNumber}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${DownloadManager.instance.formatEpisodeAudioLabel(ep)} · $statusText',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isFailed ? cs.error : cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.play_arrow_rounded, size: 20),
                    visualDensity: VisualDensity.compact,
                    tooltip: isQueued
                        ? 'Download next'
                        : (isFailed ? 'Retry' : 'Resume'),
                    onPressed: () => isQueued
                        ? dm.prioritizeQueuedDownload(item)
                        : dm.resumeDownload(item),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, size: 19, color: cs.error),
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Cancel & delete',
                    onPressed: () => dm.cancelAndDeleteDownload(
                      item.anime.id,
                      ep.episodeNumber,
                      ep.audio,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              M3EProgressIndicator.linear(
                value: frac,
                linearSize: M3EProgressIndicatorSize.s,
                strokeWidth: 3,
                trackStrokeWidth: 3,
                color: isFailed ? cs.error : cs.outline,
                trackColor: cs.outlineVariant.withValues(alpha: 0.22),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _OfflineAnimeCard extends StatefulWidget {
  const _OfflineAnimeCard({
    required this.items,
    required this.sizeText,
    required this.onOpen,
    required this.onDeleteAll,
  });

  final List<DownloadItem> items;
  final String sizeText;
  final VoidCallback onOpen;
  final VoidCallback onDeleteAll;

  @override
  State<_OfflineAnimeCard> createState() => _OfflineAnimeCardState();
}

class _OfflineAnimeCardState extends State<_OfflineAnimeCard> {
  bool _expanded = false;

  Widget _badge(BuildContext context, String text, {Color? bg, Color? fg}) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2),
      decoration: BoxDecoration(
        color: bg ?? cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: fg ?? cs.onSurfaceVariant,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final anime = widget.items.first.anime;
    var subCount = 0;
    var dubCount = 0;
    var multiCount = 0;
    for (final item in widget.items) {
      final label = DownloadManager.instance.formatEpisodeAudioLabel(
        item.episode,
      );
      if (label == 'MULTI') {
        multiCount++;
      } else if (label == 'DUB') {
        dubCount++;
      } else {
        subCount++;
      }
    }
    final quality = widget.items
        .map((i) => i.episode.quality)
        .firstWhere((q) => q != null && q.isNotEmpty, orElse: () => null);
    final sortedEps = List<DownloadItem>.from(widget.items)
      ..sort((a, b) {
        final cmp = a.episode.episodeNumber.compareTo(b.episode.episodeNumber);
        if (cmp != 0) return cmp;
        return a.episode.audio.compareTo(b.episode.audio);
      });

    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          InkWell(
            onTap: widget.onOpen,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: anime.coverUrl != null
                        ? CachedNetworkImage(
                            imageUrl: anime.coverUrl!,
                            width: 48,
                            height: 68,
                            fit: BoxFit.cover,
                            fadeInDuration: Duration.zero,
                            useOldImageOnUrlChange: true,
                          )
                        : Container(
                            width: 48,
                            height: 68,
                            color: cs.surfaceContainerHighest,
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          anime.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (multiCount > 0)
                              _badge(
                                context,
                                '$multiCount MULTI',
                                bg: cs.tertiaryContainer.withValues(alpha: 0.8),
                                fg: cs.onTertiaryContainer,
                              ),
                            if (subCount > 0)
                              _badge(
                                context,
                                '$subCount SUB',
                                bg: cs.primaryContainer.withValues(alpha: 0.7),
                                fg: cs.onPrimaryContainer,
                              ),
                            if (dubCount > 0)
                              _badge(
                                context,
                                '$dubCount DUB',
                                bg: cs.secondaryContainer.withValues(
                                  alpha: 0.8,
                                ),
                                fg: cs.onSecondaryContainer,
                              ),
                            if (quality != null) _badge(context, quality),
                            Text(
                              widget.sizeText,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: AnimatedRotation(
                      turns: _expanded ? 0.5 : 0.0,
                      duration: const Duration(milliseconds: 200),
                      child: const Icon(Icons.expand_more_rounded),
                    ),
                    tooltip: _expanded ? 'Hide episodes' : 'Show episodes',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _expanded = !_expanded),
                  ),
                  IconButton(
                    icon: Icon(Icons.delete_outline_rounded, color: cs.error),
                    tooltip: 'Delete all',
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.onDeleteAll,
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: _expanded
                ? Column(
                    children: [
                      Divider(
                        height: 1,
                        indent: 12,
                        endIndent: 12,
                        color: cs.outlineVariant.withValues(alpha: 0.25),
                      ),
                      for (int i = 0; i < sortedEps.length; i++) ...[
                        if (i > 0)
                          Divider(
                            height: 1,
                            indent: 14,
                            endIndent: 14,
                            color: cs.outlineVariant.withValues(alpha: 0.14),
                          ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
                          child: Row(
                            children: [
                              Text(
                                'EP ${sortedEps[i].episode.episodeNumber}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: _badge(
                                    context,
                                    DownloadManager.instance
                                        .formatEpisodeAudioLabel(
                                          sortedEps[i].episode,
                                        ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                DownloadsScreen._formatBytes(
                                  sortedEps[i].episode.downloadedBytes,
                                ),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(width: 4),
                              IconButton(
                                icon: Icon(
                                  Icons.delete_outline_rounded,
                                  size: 18,
                                  color: cs.error,
                                ),
                                visualDensity: VisualDensity.compact,
                                tooltip: 'Delete episode',
                                onPressed: () => DownloadManager.instance
                                    .cancelAndDeleteDownload(
                                      sortedEps[i].anime.id,
                                      sortedEps[i].episode.episodeNumber,
                                      sortedEps[i].episode.audio,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

class _EmptyDownloadsView extends StatelessWidget {
  const _EmptyDownloadsView({required this.colorScheme});

  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 44),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer.withValues(alpha: 0.55),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.download_for_offline_rounded,
              size: 28,
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'No episodes downloaded yet',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Download episodes to watch offline.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
