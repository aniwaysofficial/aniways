import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:aniways/core/database/app_database.dart';
import 'package:aniways/core/database/repositories/collection_repository.dart';
import 'package:aniways/core/widgets/anime_card.dart';
import 'package:aniways/core/widgets/aniways_loading_indicator.dart';
import 'package:aniways/core/widgets/custom_collection_dialog.dart';
import 'package:aniways/core/widgets/one_ui_bottom_sheet.dart';
import 'package:aniways/models/anime_media.dart';
import 'package:aniways/models/collection_status.dart';

/// Opens a bottom sheet to set the anime's watch status and favorite state.
Future<void> showCollectionStatusSheet(
  BuildContext context,
  AnimeMedia anime, {
  ThemeData? theme,
}) async {
  await showOneUiBottomSheet<void>(
    context: context,
    useRootNavigator: false,
    theme: theme,
    builder: (ctx) => _CollectionStatusContent(anime: anime),
  );
}

class _CollectionStatusContent extends StatefulWidget {
  const _CollectionStatusContent({required this.anime});

  final AnimeMedia anime;

  @override
  State<_CollectionStatusContent> createState() =>
      _CollectionStatusContentState();
}

class _CollectionStatusContentState extends State<_CollectionStatusContent> {
  final CollectionRepository _repo = CollectionRepository.instance;
  String? _currentStatus;
  Set<String> _customCollectionIds = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadCurrent();
  }

  Future<void> _loadCurrent() async {
    final results = await Future.wait([
      _repo.getAnimeStatus(widget.anime.id),
      _repo.getAnimeCustomCollectionIds(widget.anime.id),
    ]);
    if (!mounted) return;
    setState(() {
      _currentStatus = results[0] as String?;
      _customCollectionIds = results[1] as Set<String>;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final anime = widget.anime;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Drag Handle ─────────────────────────────────────────
              const OneUiDragHandle(margin: EdgeInsets.only(bottom: 14)),

              // ── Header: Cover + Title + Details ─────────────────────
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 48,
                      height: 68,
                      child: AnimeImage(anime.coverUrl, tint: anime.coverColor),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          anime.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            if (anime.format != null) ...[
                              Text(
                                anime.format!,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (anime.episodes != null)
                                Text(
                                  ' • ${anime.episodes} Ep',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                            ],
                            if (anime.scoreLabel != null) ...[
                              Text(
                                ' • ',
                                style: TextStyle(color: cs.onSurfaceVariant),
                              ),
                              const Icon(
                                Icons.star_rounded,
                                size: 14,
                                color: Colors.amber,
                              ),
                              const SizedBox(width: 2),
                              Text(
                                anime.scoreLabel!,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: cs.onSurface,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                    tooltip: 'Close',
                    style: IconButton.styleFrom(
                      foregroundColor: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              if (_loading)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: AniwaysLoadingIndicator(contained: true),
                  ),
                )
              else ...[
                // ── Watch Status Header ───────────────────────────────
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
                  child: Row(
                    children: [
                      Icon(
                        Icons.video_library_rounded,
                        size: 15,
                        color: cs.primary,
                      ),
                      const SizedBox(width: 7),
                      Text(
                        'WATCH STATUS',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),

                // ── Watch Status Partitioned Card ─────────────────────
                StreamBuilder<Map<String, Collection>>(
                  stream: _repo.watchSystemCollectionsMap(),
                  builder: (context, sysSnap) {
                    final sysMap = sysSnap.data ?? const <String, Collection>{};
                    return Material(
                      color: cs.surfaceContainerHigh,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                        side: BorderSide(
                          color: cs.outlineVariant.withValues(
                            alpha: isDark ? 0.20 : 0.32,
                          ),
                          width: 0.8,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (
                            int i = 0;
                            i < CollectionStatus.watchStatuses.length;
                            i++
                          ) ...[
                            if (i > 0)
                              Divider(
                                height: 1,
                                thickness: 0.8,
                                indent: 64,
                                endIndent: 16,
                                color: cs.outlineVariant.withValues(
                                  alpha: isDark ? 0.12 : 0.22,
                                ),
                              ),
                            _StatusPartitionTile(
                              opt: CollectionStatus.watchStatuses[i],
                              titleOverride:
                                  sysMap[CollectionStatus.watchStatuses[i].id]
                                      ?.name,
                              isSelected:
                                  _currentStatus ==
                                  CollectionStatus.watchStatuses[i].id,
                              isDark: isDark,
                              onTap: () async {
                                HapticFeedback.lightImpact();
                                final isSelected =
                                    _currentStatus ==
                                    CollectionStatus.watchStatuses[i].id;
                                final newStatus = isSelected
                                    ? null
                                    : CollectionStatus.watchStatuses[i].id;
                                setState(() => _currentStatus = newStatus);
                                await _repo.setAnimeStatus(anime, newStatus);
                                if (context.mounted) {
                                  Navigator.of(context).pop();
                                }
                              },
                            ),
                          ],
                          if (_currentStatus != null) ...[
                            Divider(
                              height: 1,
                              thickness: 0.8,
                              indent: 64,
                              endIndent: 16,
                              color: cs.outlineVariant.withValues(
                                alpha: isDark ? 0.12 : 0.22,
                              ),
                            ),
                            _RemoveStatusPartitionTile(
                              isDark: isDark,
                              onTap: () async {
                                HapticFeedback.lightImpact();
                                setState(() => _currentStatus = null);
                                await _repo.setAnimeStatus(anime, null);
                                if (context.mounted) {
                                  Navigator.of(context).pop();
                                }
                              },
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: 18),

                // ── Custom Collections Header ──────────────────────────
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 10),
                  child: Row(
                    children: [
                      Icon(
                        Icons.folder_special_outlined,
                        size: 15,
                        color: cs.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'CUSTOM COLLECTIONS',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),

                // ── Custom Collections Partitioned Card ────────────────
                StreamBuilder<List<Collection>>(
                  stream: _repo.watchCustomCollections(),
                  builder: (context, snapshot) {
                    final customCols = snapshot.data ?? const <Collection>[];
                    return Material(
                      color: cs.surfaceContainerHigh,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                        side: BorderSide(
                          color: cs.outlineVariant.withValues(
                            alpha: isDark ? 0.20 : 0.32,
                          ),
                          width: 0.8,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (int i = 0; i < customCols.length; i++) ...[
                            if (i > 0)
                              Divider(
                                height: 1,
                                thickness: 0.8,
                                indent: 64,
                                endIndent: 16,
                                color: cs.outlineVariant.withValues(
                                  alpha: isDark ? 0.12 : 0.22,
                                ),
                              ),
                            _CustomCollectionPartitionTile(
                              collection: customCols[i],
                              isSelected: _customCollectionIds.contains(
                                customCols[i].id,
                              ),
                              isDark: isDark,
                              onTap: () async {
                                HapticFeedback.lightImpact();
                                final colId = customCols[i].id;
                                final added = await _repo
                                    .toggleAnimeInCollection(colId, anime);
                                if (!mounted) return;
                                setState(() {
                                  if (added) {
                                    _customCollectionIds.add(colId);
                                  } else {
                                    _customCollectionIds.remove(colId);
                                  }
                                });
                              },
                            ),
                          ],
                          if (customCols.isNotEmpty)
                            Divider(
                              height: 1,
                              thickness: 0.8,
                              indent: 64,
                              endIndent: 16,
                              color: cs.outlineVariant.withValues(
                                alpha: isDark ? 0.12 : 0.22,
                              ),
                            ),
                          _NewCollectionPartitionTile(
                            isDark: isDark,
                            onTap: () async {
                              HapticFeedback.lightImpact();
                              final created =
                                  await showCreateOrEditCollectionDialog(
                                    context,
                                  );
                              if (created != null) {
                                await _repo.toggleAnimeInCollection(
                                  created.id,
                                  anime,
                                );
                                if (!mounted) return;
                                setState(() {
                                  _customCollectionIds.add(created.id);
                                });
                              }
                            },
                          ),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusPartitionTile extends StatelessWidget {
  const _StatusPartitionTile({
    required this.opt,
    this.titleOverride,
    required this.isSelected,
    required this.isDark,
    required this.onTap,
  });

  final CollectionStatus opt;
  final String? titleOverride;
  final bool isSelected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final statusColor = opt.color;

    return Material(
      color: isSelected
          ? statusColor.withValues(alpha: isDark ? 0.16 : 0.10)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: isSelected
                      ? statusColor.withValues(alpha: isDark ? 0.26 : 0.18)
                      : cs.surfaceContainerHighest.withValues(alpha: 0.65),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isSelected
                        ? statusColor.withValues(alpha: isDark ? 0.55 : 0.40)
                        : cs.outlineVariant.withValues(alpha: 0.25),
                    width: 0.8,
                  ),
                ),
                child: Icon(
                  opt.icon,
                  size: 20,
                  color: isSelected ? statusColor : cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      titleOverride ?? opt.title,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: isSelected
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: isSelected
                            ? (isDark ? Colors.white : statusColor)
                            : cs.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      opt.subtitle,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isSelected)
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: isDark ? 0.25 : 0.18),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.check_rounded,
                    size: 16,
                    color: statusColor,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RemoveStatusPartitionTile extends StatelessWidget {
  const _RemoveStatusPartitionTile({required this.isDark, required this.onTap});

  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: Colors.redAccent.withValues(
                    alpha: isDark ? 0.16 : 0.10,
                  ),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.redAccent.withValues(alpha: 0.25),
                    width: 0.8,
                  ),
                ),
                child: const Icon(
                  Icons.remove_circle_outline_rounded,
                  size: 20,
                  color: Colors.redAccent,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Remove from watch status',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.redAccent,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Clear current watch status for this anime',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CustomCollectionPartitionTile extends StatelessWidget {
  const _CustomCollectionPartitionTile({
    required this.collection,
    required this.isSelected,
    required this.isDark,
    required this.onTap,
  });

  final Collection collection;
  final bool isSelected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final accent = cs.primary;

    return Material(
      color: isSelected
          ? accent.withValues(alpha: isDark ? 0.14 : 0.10)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: isSelected
                      ? accent.withValues(alpha: isDark ? 0.24 : 0.16)
                      : cs.surfaceContainerHighest.withValues(
                          alpha: isDark ? 0.45 : 0.7,
                        ),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isSelected
                        ? accent.withValues(alpha: 0.45)
                        : cs.outlineVariant.withValues(alpha: 0.25),
                    width: 0.8,
                  ),
                ),
                child: Icon(
                  customCollectionIcon(collection.iconName),
                  size: 19,
                  color: isSelected ? accent : cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      collection.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: isSelected
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: isSelected
                            ? (isDark ? Colors.white : accent)
                            : cs.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isSelected ? 'Added to this collection' : 'Tap to add',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isSelected)
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: isDark ? 0.25 : 0.18),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.check_rounded, size: 16, color: accent),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NewCollectionPartitionTile extends StatelessWidget {
  const _NewCollectionPartitionTile({
    required this.isDark,
    required this.onTap,
  });

  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final accent = cs.primary;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.16 : 0.10),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: accent.withValues(alpha: 0.28),
                    width: 0.8,
                  ),
                ),
                child: Icon(Icons.add_rounded, size: 20, color: accent),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'New collection',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Create a custom list and add this anime',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
