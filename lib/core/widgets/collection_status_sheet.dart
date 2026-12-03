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

/// Opens a bottom sheet to set the anime's watch status and custom collections.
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
    final accent = cs.primary;

    return SafeArea(
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const OneUiDragHandle(margin: EdgeInsets.only(bottom: 14)),

            // ── Anime Header Card (matches EpisodeWatchOptionsSheet) ──
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.25),
                  width: 0.8,
                ),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 52,
                      height: 72,
                      child: AnimeImage(anime.coverUrl, tint: anime.coverColor),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (anime.statusLabel != null) ...[
                          Text(
                            anime.statusLabel!.toUpperCase(),
                            style: TextStyle(
                              color: accent,
                              fontWeight: FontWeight.w800,
                              fontSize: 10.5,
                              letterSpacing: 0.8,
                            ),
                          ),
                          const SizedBox(height: 3),
                        ],
                        Text(
                          anime.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: cs.onSurface,
                            fontSize: 13.5,
                            height: 1.25,
                          ),
                        ),
                        if (anime.format != null ||
                            anime.episodes != null ||
                            anime.scoreLabel != null) ...[
                          const SizedBox(height: 5),
                          Row(
                            children: [
                              if (anime.format != null)
                                Text(
                                  anime.format!,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              if (anime.episodes != null)
                                Text(
                                  anime.format != null
                                      ? ' • ${anime.episodes} Ep'
                                      : '${anime.episodes} Ep',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                    fontSize: 11,
                                  ),
                                ),
                              if (anime.scoreLabel != null) ...[
                                if (anime.format != null ||
                                    anime.episodes != null)
                                  Text(
                                    ' • ',
                                    style: TextStyle(
                                      color: cs.onSurfaceVariant,
                                      fontSize: 11,
                                    ),
                                  ),
                                const Icon(
                                  Icons.star_rounded,
                                  size: 13,
                                  color: Colors.amber,
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  anime.scoreLabel!,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: cs.onSurface,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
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
              // ── Watch Status ──
              _SheetSectionLabel(
                icon: Icons.video_library_rounded,
                label: 'WATCH STATUS',
                iconColor: accent,
              ),
              StreamBuilder<Map<String, Collection>>(
                stream: _repo.watchSystemCollectionsMap(),
                builder: (context, sysSnap) {
                  final sysMap = sysSnap.data ?? const <String, Collection>{};
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (
                        int i = 0;
                        i < CollectionStatus.watchStatuses.length;
                        i++
                      ) ...[
                        if (i > 0) const SizedBox(height: 4),
                        Builder(
                          builder: (context) {
                            final opt = CollectionStatus.watchStatuses[i];
                            final isSelected = _currentStatus == opt.id;
                            final statusColor = opt.color;
                            return _CollectionSheetTile(
                              icon: opt.icon,
                              iconColor: isSelected
                                  ? statusColor
                                  : cs.onSurfaceVariant,
                              iconBgColor: isSelected
                                  ? statusColor.withValues(
                                      alpha: isDark ? 0.24 : 0.16,
                                    )
                                  : cs.surfaceContainerHigh,
                              tileColor: isSelected
                                  ? statusColor.withValues(
                                      alpha: isDark ? 0.14 : 0.08,
                                    )
                                  : Colors.transparent,
                              title: sysMap[opt.id]?.name ?? opt.title,
                              titleColor: isSelected
                                  ? (isDark ? Colors.white : statusColor)
                                  : cs.onSurface,
                              subtitle: opt.subtitle,
                              isSelected: isSelected,
                              checkColor: statusColor,
                              onTap: () async {
                                HapticFeedback.lightImpact();
                                final newStatus = isSelected ? null : opt.id;
                                setState(() => _currentStatus = newStatus);
                                await _repo.setAnimeStatus(anime, newStatus);
                                if (context.mounted) {
                                  Navigator.of(context).pop();
                                }
                              },
                            );
                          },
                        ),
                      ],
                      if (_currentStatus != null) ...[
                        const SizedBox(height: 4),
                        _CollectionSheetTile(
                          icon: Icons.remove_circle_outline_rounded,
                          iconColor: cs.error,
                          iconBgColor: cs.error.withValues(
                            alpha: isDark ? 0.18 : 0.12,
                          ),
                          title: 'Remove from watch status',
                          titleColor: cs.error,
                          subtitle: 'Clear current watch status for this anime',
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
                  );
                },
              ),

              const SizedBox(height: 14),
              Divider(
                height: 1,
                color: cs.outlineVariant.withValues(alpha: 0.20),
              ),
              const SizedBox(height: 14),

              // ── Custom Collections ──
              _SheetSectionLabel(
                icon: Icons.folder_special_outlined,
                label: 'CUSTOM COLLECTIONS',
                iconColor: cs.onSurfaceVariant,
              ),
              StreamBuilder<List<Collection>>(
                stream: _repo.watchCustomCollections(),
                builder: (context, snapshot) {
                  final customCols = snapshot.data ?? const <Collection>[];
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (int i = 0; i < customCols.length; i++) ...[
                        if (i > 0) const SizedBox(height: 4),
                        Builder(
                          builder: (context) {
                            final col = customCols[i];
                            final isSelected = _customCollectionIds.contains(
                              col.id,
                            );
                            return _CollectionSheetTile(
                              icon: customCollectionIcon(col.iconName),
                              iconColor: isSelected
                                  ? accent
                                  : cs.onSurfaceVariant,
                              iconBgColor: isSelected
                                  ? accent.withValues(
                                      alpha: isDark ? 0.22 : 0.14,
                                    )
                                  : cs.surfaceContainerHigh,
                              tileColor: isSelected
                                  ? accent.withValues(
                                      alpha: isDark ? 0.14 : 0.08,
                                    )
                                  : Colors.transparent,
                              title: col.name,
                              titleColor: isSelected
                                  ? (isDark ? Colors.white : accent)
                                  : cs.onSurface,
                              subtitle: isSelected
                                  ? 'Added to this collection'
                                  : 'Tap to add',
                              isSelected: isSelected,
                              checkColor: accent,
                              onTap: () async {
                                HapticFeedback.lightImpact();
                                final added = await _repo
                                    .toggleAnimeInCollection(col.id, anime);
                                if (!mounted) return;
                                setState(() {
                                  if (added) {
                                    _customCollectionIds.add(col.id);
                                  } else {
                                    _customCollectionIds.remove(col.id);
                                  }
                                });
                              },
                            );
                          },
                        ),
                      ],
                      if (customCols.isNotEmpty) const SizedBox(height: 4),
                      _CollectionSheetTile(
                        icon: Icons.add_rounded,
                        iconColor: accent,
                        iconBgColor: accent.withValues(
                          alpha: isDark ? 0.22 : 0.14,
                        ),
                        title: 'New collection',
                        titleColor: accent,
                        subtitle: 'Create a custom list and add this anime',
                        onTap: () async {
                          HapticFeedback.lightImpact();
                          final created =
                              await showCreateOrEditCollectionDialog(context);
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
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SheetSectionLabel extends StatelessWidget {
  const _SheetSectionLabel({
    required this.icon,
    required this.label,
    required this.iconColor,
  });

  final IconData icon;
  final String label;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
      child: Row(
        children: [
          Icon(icon, size: 14, color: iconColor),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: cs.onSurfaceVariant,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}

class _CollectionSheetTile extends StatelessWidget {
  const _CollectionSheetTile({
    required this.icon,
    required this.iconColor,
    required this.iconBgColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.tileColor = Colors.transparent,
    this.titleColor,
    this.isSelected = false,
    this.checkColor,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBgColor;
  final Color tileColor;
  final String title;
  final Color? titleColor;
  final String subtitle;
  final bool isSelected;
  final Color? checkColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final effectiveCheckColor = checkColor ?? cs.primary;

    return Material(
      color: tileColor,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: iconBgColor,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: iconColor, size: 20),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: isSelected
                            ? FontWeight.w800
                            : FontWeight.w700,
                        color: titleColor ?? cs.onSurface,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant.withValues(alpha: 0.72),
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (isSelected)
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: effectiveCheckColor.withValues(
                      alpha: isDark ? 0.25 : 0.16,
                    ),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.check_rounded,
                    size: 15,
                    color: effectiveCheckColor,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
