import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:aniways/core/database/app_database.dart';
import 'package:aniways/core/database/repositories/collection_repository.dart';
import 'package:aniways/core/responsive.dart';
import 'package:aniways/core/services/blurred_cover_service.dart';
import 'package:aniways/core/storage/shared_preferences_service.dart';
import 'package:aniways/core/widgets/anime_card.dart';
import 'package:aniways/core/widgets/aniways_loading_indicator.dart';
import 'package:aniways/core/widgets/custom_collection_dialog.dart';
import 'package:aniways/core/widgets/one_ui_bottom_sheet.dart';
import 'package:aniways/core/widgets/one_ui_scroll_view.dart';
import 'package:aniways/models/anime_media.dart';
import 'package:aniways/models/collection_status.dart';
import 'package:aniways/navigation/main_navigation.dart'
    show MainNavigation, navBarClearance, pushFullScreen;
import 'package:aniways/screens/collection_detail_screen.dart';
import 'package:aniways/screens/stats/watch_stats_screen.dart';

enum _LibraryMode { statuses, collections }

/// Library & Saved screen - switch cleanly between built-in watch statuses
/// and user-created custom collection cards.
class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key});

  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  _LibraryMode _mode = _LibraryMode.statuses;
  String _selectedStatusId = CollectionStatus.watching.id;
  final ScrollController _tabsScrollController = ScrollController();
  final Map<String, GlobalKey> _tabKeys = {};
  List<Collection> _customCollections = const [];
  Map<String, Collection> _systemCollections = const {};
  StreamSubscription<List<Collection>>? _customSub;
  StreamSubscription<Map<String, Collection>>? _systemSub;

  static const List<CollectionStatus> _statuses = CollectionStatus.all;

  GlobalKey _keyForTab(String id) => _tabKeys.putIfAbsent(id, GlobalKey.new);

  @override
  void initState() {
    super.initState();
    _customSub = CollectionRepository.instance.watchCustomCollections().listen((
      customs,
    ) {
      if (!mounted) return;
      setState(() => _customCollections = customs);
    });
    _systemSub = CollectionRepository.instance
        .watchSystemCollectionsMap()
        .listen((map) {
          if (!mounted) return;
          setState(() => _systemCollections = map);
        });
  }

  @override
  void dispose() {
    _customSub?.cancel();
    _systemSub?.cancel();
    _tabsScrollController.dispose();
    super.dispose();
  }

  void _selectStatus(String id) {
    if (_selectedStatusId == id) return;
    HapticFeedback.selectionClick();
    setState(() => _selectedStatusId = id);
    _scrollToTab(id);
  }

  void _scrollToTab(String id) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _tabKeys[id]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          alignment: 0.5,
        );
      }
    });
  }

  void _selectNextStatusTab() {
    final curIndex = _statuses.indexWhere((c) => c.id == _selectedStatusId);
    if (curIndex >= 0 && curIndex < _statuses.length - 1) {
      _selectStatus(_statuses[curIndex + 1].id);
    }
  }

  void _selectPreviousStatusTab() {
    final curIndex = _statuses.indexWhere((c) => c.id == _selectedStatusId);
    if (curIndex > 0) {
      _selectStatus(_statuses[curIndex - 1].id);
    }
  }

  Future<void> _createNewCollection() async {
    HapticFeedback.selectionClick();
    final created = await showCreateOrEditCollectionDialog(context);
    if (created != null && mounted) {
      setState(() => _mode = _LibraryMode.collections);
    }
  }

  Future<void> _showCollectionOptionsSheet({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required List<Widget> Function(BuildContext sheetContext) actionsBuilder,
  }) async {
    await showOneUiBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        final isDark = theme.brightness == Brightness.dark;

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const OneUiDragHandle(margin: EdgeInsets.only(bottom: 14)),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: iconColor.withValues(
                            alpha: isDark ? 0.22 : 0.14,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(icon, color: iconColor, size: 22),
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
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: cs.onSurface,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant.withValues(
                                  alpha: 0.78,
                                ),
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Divider(
                  height: 1,
                  color: cs.outlineVariant.withValues(alpha: 0.20),
                ),
                const SizedBox(height: 10),
                ...actionsBuilder(ctx),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showSystemCollectionActions(
    CollectionStatus status,
    Collection? dbCol,
  ) async {
    if (dbCol == null) return;
    HapticFeedback.mediumImpact();
    final isRenamed = dbCol.name != status.title;

    await _showCollectionOptionsSheet(
      icon: status.icon,
      iconColor: status.color,
      title: dbCol.name,
      subtitle: 'Built-in list · Renameable',
      actionsBuilder: (ctx) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        final isDark = theme.brightness == Brightness.dark;
        return [
          _SavedSheetActionTile(
            icon: Icons.edit_outlined,
            iconColor: cs.primary,
            iconBgColor: cs.primary.withValues(alpha: isDark ? 0.22 : 0.14),
            title: 'Rename List',
            subtitle: 'Change display name for this list',
            onTap: () async {
              Navigator.of(ctx).pop();
              await showCreateOrEditCollectionDialog(
                context,
                existing: dbCol,
              );
            },
          ),
          if (isRenamed) ...[
            const SizedBox(height: 4),
            _SavedSheetActionTile(
              icon: Icons.restart_alt_rounded,
              iconColor: status.color,
              iconBgColor: status.color.withValues(
                alpha: isDark ? 0.22 : 0.14,
              ),
              title: 'Reset to "${status.title}"',
              subtitle: 'Restore default list name',
              onTap: () async {
                Navigator.of(ctx).pop();
                await CollectionRepository.instance.renameSystemCollection(
                  status.id,
                  name: status.title,
                );
              },
            ),
          ],
        ];
      },
    );
  }

  Future<void> _showCustomCollectionActions(Collection col) async {
    HapticFeedback.mediumImpact();
    await _showCollectionOptionsSheet(
      icon: customCollectionIcon(col.iconName),
      iconColor: Theme.of(context).colorScheme.primary,
      title: col.name,
      subtitle: 'Custom collection',
      actionsBuilder: (ctx) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        final isDark = theme.brightness == Brightness.dark;
        return [
          _SavedSheetActionTile(
            icon: Icons.edit_outlined,
            iconColor: cs.primary,
            iconBgColor: cs.primary.withValues(alpha: isDark ? 0.22 : 0.14),
            title: 'Rename or Change Icon',
            subtitle: 'Customize this collection',
            onTap: () async {
              Navigator.of(ctx).pop();
              await showCreateOrEditCollectionDialog(
                context,
                existing: col,
              );
            },
          ),
          const SizedBox(height: 4),
          _SavedSheetActionTile(
            icon: Icons.delete_outline_rounded,
            iconColor: cs.error,
            iconBgColor: cs.error.withValues(alpha: isDark ? 0.18 : 0.12),
            title: 'Delete Collection',
            titleColor: cs.error,
            subtitle: 'Anime stay in your other watch statuses',
            onTap: () async {
              Navigator.of(ctx).pop();
              final confirmed = await showOneUiBottomSheet<bool>(
                context: context,
                builder: (dCtx) {
                  final dCs = Theme.of(dCtx).colorScheme;
                  return SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const OneUiDragHandle(
                            margin: EdgeInsets.only(bottom: 14),
                          ),
                          Text(
                            'Delete "${col.name}"?',
                            style: Theme.of(dCtx).textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Anime in this list will not be removed from your other watch statuses.',
                            style: Theme.of(dCtx).textTheme.bodyMedium
                                ?.copyWith(color: dCs.onSurfaceVariant),
                          ),
                          const SizedBox(height: 20),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () =>
                                      Navigator.of(dCtx).pop(false),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 14,
                                    ),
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
                                    backgroundColor: dCs.error,
                                    foregroundColor: dCs.onError,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 14,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  onPressed: () => Navigator.of(dCtx).pop(true),
                                  child: const Text('Delete'),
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
              if (confirmed == true) {
                await CollectionRepository.instance.deleteCustomCollection(
                  col.id,
                );
              }
            },
          ),
        ];
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final inset = pageInset(context);

    return Scaffold(
      body: _mode == _LibraryMode.statuses
          ? _buildStatusesBody(context, cs, inset)
          : _buildCollectionsBody(context, cs, inset),
    );
  }

  Widget _buildHeader(BuildContext context, ColorScheme cs, double inset) {
    final isStatuses = _mode == _LibraryMode.statuses;
    return OneUiSliverHeader(
      title: 'Library',
      showBackButton: false,
      actions: [
        IconButton(
          icon: const Icon(Icons.bar_chart_rounded),
          tooltip: 'Watch Stats',
          onPressed: () {
            HapticFeedback.selectionClick();
            pushFullScreen(context, const WatchStatsScreen());
          },
        ),
      ],
      bottom: PreferredSize(
        preferredSize: Size.fromHeight(isStatuses ? 98 : 42),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildModeSwitcher(context, cs, inset),
            if (isStatuses) _buildStatusChips(context, cs, inset),
          ],
        ),
      ),
    );
  }

  Widget _buildModeSwitcher(
    BuildContext context,
    ColorScheme cs,
    double inset,
  ) {
    final customCount = _customCollections.length;
    final isStatuses = _mode == _LibraryMode.statuses;
    final isCollections = _mode == _LibraryMode.collections;

    Widget tab({
      required bool selected,
      required IconData icon,
      required String label,
      required VoidCallback onTap,
    }) {
      return Expanded(
        child: InkWell(
          onTap: onTap,
          splashColor: cs.primary.withValues(alpha: 0.08),
          highlightColor: Colors.transparent,
          child: SizedBox(
            height: 40,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        icon,
                        size: 16,
                        color: selected ? cs.primary : cs.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: selected ? cs.onSurface : cs.onSurfaceVariant,
                          letterSpacing: -0.1,
                        ),
                      ),
                    ],
                  ),
                ),
                LayoutBuilder(
                  builder: (context, constraints) {
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      height: 3,
                      width: selected ? constraints.maxWidth * 0.8 : 0,
                      decoration: BoxDecoration(
                        color: cs.primary,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 0, inset, 2),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: cs.outlineVariant.withValues(alpha: 0.22),
              width: 1,
            ),
          ),
        ),
        child: Row(
          children: [
            tab(
              selected: isStatuses,
              icon: Icons.bookmarks_outlined,
              label: 'Statuses',
              onTap: () {
                if (isStatuses) return;
                HapticFeedback.selectionClick();
                setState(() => _mode = _LibraryMode.statuses);
              },
            ),
            tab(
              selected: isCollections,
              icon: Icons.folder_special_outlined,
              label: customCount > 0
                  ? 'Collections ($customCount)'
                  : 'Collections',
              onTap: () {
                if (isCollections) return;
                HapticFeedback.selectionClick();
                setState(() => _mode = _LibraryMode.collections);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusesBody(
    BuildContext context,
    ColorScheme cs,
    double inset,
  ) {
    return StreamBuilder<List<AnimeMedia>>(
      stream: CollectionRepository.instance.watchCollection(_selectedStatusId),
      builder: (context, snapshot) {
        final isLoading =
            snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData;
        final items = snapshot.data ?? const [];

        return GestureDetector(
          onHorizontalDragEnd: (details) {
            final velocity = details.primaryVelocity ?? 0;
            if (velocity < -250) {
              _selectNextStatusTab();
            } else if (velocity > 250) {
              _selectPreviousStatusTab();
            }
          },
          child: CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              _buildHeader(context, cs, inset),
              if (isLoading)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: AniwaysLoadingIndicator(contained: true),
                  ),
                )
              else if (items.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _buildStatusEmptyState(context, cs),
                )
              else ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(inset, 8, inset, 12),
                    child: Text(
                      '${items.length} ${items.length == 1 ? 'title' : 'titles'}',
                      style: TextStyle(
                        color: cs.onSurfaceVariant,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: inset),
                  sliver: ValueListenableBuilder<AnimeGridConfig>(
                    valueListenable:
                        SharedPreferencesService().gridLayoutNotifier,
                    builder: (context, gridConfig, _) {
                      return SliverGrid.builder(
                        gridDelegate: buildAnimeGridDelegate(
                          context,
                          inset,
                          config: gridConfig,
                        ),
                        itemCount: items.length,
                        itemBuilder: (context, i) {
                          return AnimeCard(
                            anime: items[i],
                            heroPrefix: 'saved-$_selectedStatusId',
                            showScoreBadge: gridConfig.showScoreBadge,
                            showTitle: gridConfig.showTitle,
                            showSubtitle: gridConfig.showSubtitle,
                            cardStyle: gridConfig.effectiveCardStyle,
                            compact:
                                gridConfig.density == AnimeGridDensity.compact,
                          );
                        },
                      );
                    },
                  ),
                ),
                SliverToBoxAdapter(
                  child: SizedBox(height: navBarClearance(context)),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildCollectionsBody(
    BuildContext context,
    ColorScheme cs,
    double inset,
  ) {
    return StreamBuilder<Map<String, int>>(
      stream: CollectionRepository.instance.watchAllCollectionCounts(),
      builder: (context, countSnap) {
        final counts = countSnap.data ?? const <String, int>{};

        return StreamBuilder<Map<String, List<String>>>(
          stream: CollectionRepository.instance
              .watchCustomCollectionCoverPreviews(),
          builder: (context, previewSnap) {
            final previews = previewSnap.data ?? const <String, List<String>>{};

            return CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                _buildHeader(context, cs, inset),
                if (_customCollections.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _buildCollectionsEmptyState(context, cs),
                  )
                else ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(inset, 10, inset, 12),
                      child: Text(
                        '${_customCollections.length} ${_customCollections.length == 1 ? 'collection' : 'collections'}',
                        style: TextStyle(
                          color: cs.onSurfaceVariant,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: inset),
                    sliver: SliverGrid.builder(
                      gridDelegate: _buildCollectionGridDelegate(
                        context,
                        inset,
                      ),
                      itemCount: _customCollections.length + 1,
                      itemBuilder: (context, i) {
                        if (i == _customCollections.length) {
                          return _NewCollectionCard(
                            onTap: _createNewCollection,
                          );
                        }
                        final col = _customCollections[i];
                        return _CustomCollectionCard(
                          collection: col,
                          count: counts[col.id] ?? 0,
                          coverUrls: previews[col.id] ?? const [],
                          onTap: () {
                            HapticFeedback.selectionClick();
                            pushFullScreen(
                              context,
                              CollectionDetailScreen(initialCollection: col),
                            );
                          },
                          onMoreTap: () => _showCustomCollectionActions(col),
                        );
                      },
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: SizedBox(height: navBarClearance(context)),
                  ),
                ],
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildStatusChips(BuildContext context, ColorScheme cs, double inset) {
    return StreamBuilder<Map<String, int>>(
      stream: CollectionRepository.instance.watchAllCollectionCounts(),
      builder: (context, countSnapshot) {
        final counts = countSnapshot.data ?? const {};

        return SizedBox(
          height: 56,
          child: SingleChildScrollView(
            controller: _tabsScrollController,
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: EdgeInsets.symmetric(horizontal: inset),
            child: Row(
              children: [
                for (int i = 0; i < _statuses.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  _LibraryTabPill(
                    key: _keyForTab(_statuses[i].id),
                    icon: _statuses[i].icon,
                    label:
                        _systemCollections[_statuses[i].id]?.name ??
                        _statuses[i].title,
                    count: counts[_statuses[i].id] ?? 0,
                    isSelected: _selectedStatusId == _statuses[i].id,
                    onTap: () => _selectStatus(_statuses[i].id),
                    onLongPress: () => _showSystemCollectionActions(
                      _statuses[i],
                      _systemCollections[_statuses[i].id],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  SliverGridDelegate _buildCollectionGridDelegate(
    BuildContext context,
    double inset,
  ) {
    final gridWidth = context.contentWidth - inset * 2;
    const crossSpacing = 12.0;
    final columns = context.layoutSize.isCompact
        ? 2
        : gridColumns(
            gridWidth,
            minTileWidth: 160,
            maxColumns: 4,
            spacing: crossSpacing,
          );

    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns,
      mainAxisExtent: 112,
      mainAxisSpacing: 12,
      crossAxisSpacing: crossSpacing,
    );
  }

  Widget _buildStatusEmptyState(BuildContext context, ColorScheme cs) {
    final current = _statuses.firstWhere(
      (c) => c.id == _selectedStatusId,
      orElse: () => _statuses.first,
    );
    final title = _systemCollections[current.id]?.name ?? current.title;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: cs.primary.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(current.icon, size: 34, color: cs.primary),
            ),
            const SizedBox(height: 18),
            Text(
              'No titles in $title',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              'Add anime to $title to access them quickly here.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant, height: 1.4),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => MainNavigation.switchToTab(1),
              icon: const Icon(Icons.explore_rounded, size: 20),
              label: const Text('Explore Anime'),
              style: FilledButton.styleFrom(
                backgroundColor: cs.primary,
                foregroundColor: cs.onPrimary,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                textStyle: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ),
            const SizedBox(height: 48),
          ],
        ),
      ),
    );
  }

  Widget _buildCollectionsEmptyState(BuildContext context, ColorScheme cs) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: cs.primary.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.folder_special_outlined,
                size: 34,
                color: cs.primary,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'No custom collections yet',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              'Create collections like "Weekend Binge" to organize anime your way.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant, height: 1.4),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _createNewCollection,
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text('Create Collection'),
              style: FilledButton.styleFrom(
                backgroundColor: cs.primary,
                foregroundColor: cs.onPrimary,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                textStyle: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ),
            const SizedBox(height: 48),
          ],
        ),
      ),
    );
  }
}

class _CustomCollectionCard extends StatelessWidget {
  const _CustomCollectionCard({
    required this.collection,
    required this.count,
    required this.coverUrls,
    required this.onTap,
    required this.onMoreTap,
  });

  final Collection collection;
  final int count;
  final List<String> coverUrls;
  final VoidCallback onTap;
  final VoidCallback onMoreTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final icon = customCollectionIcon(collection.iconName);
    final coverUrl = coverUrls.isNotEmpty ? coverUrls.first : null;

    final baseColor = isDark
        ? const Color(0xFF1C1C20)
        : cs.surfaceContainerHighest;
    final textColor = isDark ? Colors.white : cs.onSurface;
    final subColor = isDark
        ? Colors.white.withValues(alpha: 0.72)
        : cs.onSurfaceVariant;
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : cs.outlineVariant.withValues(alpha: 0.35);
    final badgeBg = isDark
        ? Colors.black.withValues(alpha: 0.28)
        : Colors.white.withValues(alpha: 0.75);
    final badgeBorder = isDark
        ? Colors.white.withValues(alpha: 0.16)
        : Colors.black.withValues(alpha: 0.08);
    final badgeIconColor = isDark ? Colors.white : cs.onSurface;

    final scrimColors = isDark
        ? [
            Colors.black.withValues(alpha: 0.05),
            Colors.black.withValues(alpha: 0.25),
            Colors.black.withValues(alpha: 0.70),
            Colors.black.withValues(alpha: 0.90),
          ]
        : [
            Colors.white.withValues(alpha: 0.05),
            Colors.white.withValues(alpha: 0.20),
            Colors.white.withValues(alpha: 0.65),
            Colors.white.withValues(alpha: 0.88),
          ];
    const scrimStops = [0.0, 0.40, 0.75, 1.0];

    return RepaintBoundary(
      child: Material(
        color: baseColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: borderColor, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onMoreTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: BlurredCardCover(
                  url: coverUrl,
                  fallback: ColoredBox(
                    color: cs.primary.withValues(alpha: isDark ? 0.12 : 0.08),
                  ),
                ),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: scrimStops,
                      colors: scrimColors,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(13),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: badgeBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: badgeBorder, width: 1),
                          ),
                          child: Icon(icon, size: 17, color: badgeIconColor),
                        ),
                        GestureDetector(
                          onTap: onMoreTap,
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: badgeBg,
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(color: badgeBorder, width: 1),
                            ),
                            child: Icon(
                              Icons.more_horiz_rounded,
                              size: 16,
                              color: badgeIconColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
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
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: textColor,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              Text(
                                '$count ${count == 1 ? 'title' : 'titles'}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: subColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: subColor,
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
    );
  }
}

class _NewCollectionCard extends StatelessWidget {
  const _NewCollectionCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainerLow.withValues(alpha: 0.65),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: cs.primary.withValues(alpha: 0.35), width: 1.2),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: cs.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.add_rounded, size: 19, color: cs.primary),
              ),
              Text(
                'New Collection',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: cs.primary,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LibraryTabPill extends StatelessWidget {
  const _LibraryTabPill({
    super.key,
    required this.icon,
    required this.label,
    required this.count,
    required this.isSelected,
    required this.onTap,
    this.onLongPress,
  });

  final IconData icon;
  final String label;
  final int count;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(22),
        splashColor: cs.primary.withValues(alpha: 0.14),
        highlightColor: Colors.transparent,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? cs.primary
                : cs.surfaceContainerHighest.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: isSelected
                  ? cs.primary
                  : cs.outlineVariant.withValues(alpha: 0.35),
              width: 1,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: cs.primary.withValues(alpha: 0.32),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: isSelected ? cs.onPrimary : cs.onSurfaceVariant,
              ),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                  color: isSelected ? cs.onPrimary : cs.onSurface,
                  letterSpacing: -0.1,
                ),
              ),
              if (count > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? cs.onPrimary.withValues(alpha: 0.22)
                        : cs.surface.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: isSelected ? cs.onPrimary : cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SavedSheetActionTile extends StatelessWidget {
  const _SavedSheetActionTile({
    required this.icon,
    required this.iconColor,
    required this.iconBgColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.titleColor,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBgColor;
  final String title;
  final String subtitle;
  final Color? titleColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Material(
      color: Colors.transparent,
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
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: titleColor ?? cs.onSurface,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant.withValues(alpha: 0.72),
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: cs.onSurfaceVariant.withValues(alpha: 0.4),
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
