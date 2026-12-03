import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:aniways/core/database/app_database.dart';
import 'package:aniways/core/database/repositories/collection_repository.dart';
import 'package:aniways/core/responsive.dart';
import 'package:aniways/core/storage/shared_preferences_service.dart';
import 'package:aniways/core/widgets/anime_card.dart';
import 'package:aniways/core/widgets/aniways_loading_indicator.dart';
import 'package:aniways/core/widgets/custom_collection_dialog.dart';
import 'package:aniways/core/widgets/one_ui_bottom_sheet.dart';
import 'package:aniways/core/widgets/one_ui_scroll_view.dart';
import 'package:aniways/models/anime_media.dart';
import 'package:aniways/navigation/main_navigation.dart' show MainNavigation;

/// Full-screen view for a single user-created custom collection.
class CollectionDetailScreen extends StatelessWidget {
  const CollectionDetailScreen({super.key, required this.initialCollection});

  final Collection initialCollection;

  Future<void> _showActions(BuildContext context, Collection col) async {
    HapticFeedback.mediumImpact();
    await showOneUiBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const OneUiDragHandle(margin: EdgeInsets.only(bottom: 14)),
                ListTile(
                  leading: Icon(customCollectionIcon(col.iconName)),
                  title: Text(
                    col.name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text('Custom collection'),
                ),
                const Divider(height: 12),
                ListTile(
                  leading: const Icon(Icons.edit_outlined),
                  title: const Text('Rename or Change Icon'),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    await showCreateOrEditCollectionDialog(
                      context,
                      existing: col,
                    );
                  },
                ),
                ListTile(
                  leading: Icon(Icons.delete_outline_rounded, color: cs.error),
                  title: Text(
                    'Delete Collection',
                    style: TextStyle(
                      color: cs.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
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
                                  style: Theme.of(dCtx)
                                      .textTheme
                                      .titleLarge
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Anime in this list will not be removed from your other watch statuses.',
                                  style: Theme.of(dCtx)
                                      .textTheme
                                      .bodyMedium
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
                                            borderRadius:
                                                BorderRadius.circular(14),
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
                                            borderRadius:
                                                BorderRadius.circular(14),
                                          ),
                                        ),
                                        onPressed: () =>
                                            Navigator.of(dCtx).pop(true),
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
                      await CollectionRepository.instance
                          .deleteCustomCollection(col.id);
                      if (context.mounted) Navigator.of(context).pop();
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final inset = pageInset(context);

    return StreamBuilder<List<Collection>>(
      stream: CollectionRepository.instance.watchCustomCollections(),
      builder: (context, colSnap) {
        final col = (colSnap.data ?? const <Collection>[])
            .cast<Collection?>()
            .firstWhere(
              (c) => c?.id == initialCollection.id,
              orElse: () => initialCollection,
            )!;

        return Scaffold(
          body: StreamBuilder<List<AnimeMedia>>(
            stream: CollectionRepository.instance.watchCollection(col.id),
            builder: (context, snapshot) {
              final isLoading =
                  snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData;
              final items = snapshot.data ?? const [];

              return CustomScrollView(
                physics: const BouncingScrollPhysics(),
                slivers: [
                  OneUiSliverHeader(
                    title: col.name,
                    actions: [
                      IconButton(
                        icon: const Icon(Icons.more_vert_rounded),
                        tooltip: 'Manage Collection',
                        onPressed: () => _showActions(context, col),
                      ),
                    ],
                  ),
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
                      child: Center(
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
                                  customCollectionIcon(col.iconName),
                                  size: 34,
                                  color: cs.primary,
                                ),
                              ),
                              const SizedBox(height: 18),
                              Text(
                                'No titles in ${col.name}',
                                textAlign: TextAlign.center,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Open any anime and tap Save to add it to this collection.',
                                textAlign: TextAlign.center,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: cs.onSurfaceVariant,
                                      height: 1.4,
                                    ),
                              ),
                              const SizedBox(height: 20),
                              FilledButton.icon(
                                onPressed: () {
                                  Navigator.of(context).pop();
                                  MainNavigation.switchToTab(1);
                                },
                                icon: const Icon(Icons.explore_rounded, size: 20),
                                label: const Text('Explore Anime'),
                              ),
                            ],
                          ),
                        ),
                      ),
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
                                heroPrefix: 'collection-${col.id}',
                                showScoreBadge: gridConfig.showScoreBadge,
                                showTitle: gridConfig.showTitle,
                                showSubtitle: gridConfig.showSubtitle,
                                cardStyle: gridConfig.effectiveCardStyle,
                                compact:
                                    gridConfig.density ==
                                    AnimeGridDensity.compact,
                              );
                            },
                          );
                        },
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: MediaQuery.viewPaddingOf(context).bottom + 32,
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        );
      },
    );
  }
}

