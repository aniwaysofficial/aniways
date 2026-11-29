import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:aniways/core/database/repositories/download_repository.dart';
import 'package:aniways/core/database/repositories/watch_repository.dart';
import 'package:aniways/core/responsive.dart';
import 'package:aniways/core/services/download_manager.dart';
import 'package:aniways/core/services/image_cache_service.dart';
import 'package:aniways/core/storage/shared_preferences_service.dart';
import 'package:aniways/core/theme/category_colors.dart';
import 'package:aniways/core/widgets/aniways_snackbar.dart';
import 'package:aniways/core/widgets/one_ui_bottom_sheet.dart';
import 'package:aniways/core/widgets/one_ui_scroll_view.dart';
import 'package:aniways/navigation/main_navigation.dart' show pushFullScreen;
import 'package:aniways/providers/theme_provider.dart';
import 'package:aniways/screens/downloads/downloads_screen.dart';
import 'package:aniways/screens/settings/settings_components.dart';
import 'package:aniways/screens/settings_screen.dart';

/// Settings screen for image cache limits, cache cleanup, watch history reset,
/// and restoring factory defaults.
class StorageDataScreen extends StatefulWidget {
  const StorageDataScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<StorageDataScreen> createState() => _StorageDataScreenState();
}

class _StorageDataScreenState extends State<StorageDataScreen> {
  final SharedPreferencesService _prefs = SharedPreferencesService();
  final ImageCacheService _cacheService = ImageCacheService.instance;

  int _cacheSizeBytes = 0;
  bool _isLoadingCacheSize = true;

  @override
  void initState() {
    super.initState();
    _loadCacheSize();
  }

  Future<void> _loadCacheSize() async {
    setState(() => _isLoadingCacheSize = true);
    final size = await _cacheService.getCacheSizeBytes();
    if (mounted) {
      setState(() {
        _cacheSizeBytes = size;
        _isLoadingCacheSize = false;
      });
    }
  }

  Future<void> _confirmClearCache() async {
    final confirmed = await showOneUiConfirmSheet(
      context: context,
      title: 'Clear Image Cache?',
      message:
          'This will remove all downloaded poster covers, banners, and thumbnails (${ImageCacheService.formatBytes(_cacheSizeBytes)}). They will automatically reload as you browse.',
      confirmLabel: 'Clear',
      destructive: true,
    );

    if (confirmed == true && mounted) {
      await _cacheService.clearCache();
      await _loadCacheSize();
      if (mounted) {
        AniwaysSnackBar.show(
          context,
          message: 'Image cache cleared successfully!',
          icon: Icons.cleaning_services_rounded,
        );
      }
    }
  }

  Future<void> _confirmClearHistory() async {
    final confirmed = await showOneUiConfirmSheet(
      context: context,
      title: 'Clear Watch History?',
      message:
          'This will clear episode playback progress and remove all items from Continue Watching. Your library collections and watch time stats will remain safe.',
      confirmLabel: 'Clear History',
      destructive: true,
    );

    if (confirmed == true && mounted) {
      await WatchRepository.instance.clearAllWatchHistory();
      if (mounted) {
        AniwaysSnackBar.show(
          context,
          message: 'Watch history cleared!',
          icon: Icons.history_rounded,
        );
      }
    }
  }

  Future<void> _confirmResetSettings() async {
    final confirmed = await showOneUiConfirmSheet(
      context: context,
      title: 'Reset Settings to Default?',
      message:
          'This will revert appearance, player, playback, content, and notification preferences back to their factory defaults. Your anime library, watch history, backups, and downloads will remain safe.',
      confirmLabel: 'Reset Settings',
      destructive: true,
    );

    if (confirmed == true && mounted) {
      await _prefs.resetSettingsToDefault();
      if (mounted) {
        context.read<ThemeProvider>().reload();
        setState(() {});
        AniwaysSnackBar.show(
          context,
          message: 'Settings have been reset to default!',
          icon: Icons.restore_rounded,
        );
      }
    }
  }

  Future<void> _confirmDeleteAllDownloads(
    List<DownloadItem> items,
    int totalBytes,
  ) async {
    if (items.isEmpty) return;
    final sizeText = ImageCacheService.formatBytes(totalBytes);
    final confirmed = await showOneUiConfirmSheet(
      context: context,
      title: 'Delete All Offline Episodes?',
      message:
          'This will remove all ${items.length} downloaded or queued ${items.length == 1 ? 'episode' : 'episodes'} ($sizeText) from your device.',
      confirmLabel: 'Delete All',
      destructive: true,
    );

    if (confirmed == true && mounted) {
      final animeIds = items.map((e) => e.anime.id).toSet();
      for (final id in animeIds) {
        await DownloadManager.instance.deleteAnimeDownloads(id);
      }
      if (mounted) {
        AniwaysSnackBar.show(
          context,
          message: 'All offline episodes deleted ($sizeText freed)',
          icon: Icons.delete_sweep_rounded,
        );
      }
    }
  }

  void _openDownloads() {
    final isWide = context.layoutSize.atLeast(WindowSize.expanded);
    if (isWide) {
      SettingsScreen.requestOpenDownloads();
    } else {
      pushFullScreen(context, const DownloadsScreen());
    }
  }

  @override
  Widget build(BuildContext context) {
    final cat = CategoryColors.of(context);
    final maxCacheMb = _prefs.maxImageCacheMb;
    final cacheSizeText = _isLoadingCacheSize
        ? 'Calculating...'
        : 'Used: ${ImageCacheService.formatBytes(_cacheSizeBytes)}';

    return Scaffold(
      body: StreamBuilder<List<DownloadItem>>(
        stream: DownloadRepository.instance.watchAllDownloads(),
        builder: (context, dlSnap) {
          final allDownloads = dlSnap.data ?? const <DownloadItem>[];
          final completedDownloads = allDownloads
              .where((d) => d.episode.status == DownloadStatus.completed)
              .toList();
          final totalDownloadBytes = allDownloads.fold<int>(
            0,
            (sum, d) => sum + d.episode.downloadedBytes,
          );
          final uniqueCompletedEpisodes = completedDownloads
              .map((d) => '${d.anime.id}_${d.episode.episodeNumber}')
              .toSet()
              .length;
          final downloadsSubtitle = allDownloads.isEmpty
              ? 'No offline episodes'
              : '${ImageCacheService.formatBytes(totalDownloadBytes)} · $uniqueCompletedEpisodes ${uniqueCompletedEpisodes == 1 ? 'episode' : 'episodes'}';

          return OneUiScrollView(
            title: 'Storage & Data',
            showBackButton: !widget.embedded,
            bottomPadding: MediaQuery.viewPaddingOf(context).bottom + 32,
            children: [
              const SettingsSectionHeader('Storage & Cache'),
              Padding(
                padding: kSettingsHorizontalPadding,
                child: Column(
                  children: [
                    SettingsSelectorTile<int>(
                      icon: Icons.storage_rounded,
                      color: cat.downloads,
                      title: 'Max Image Cache Size',
                      subtitle: maxCacheMb >= 1000 ? '1 GB' : '$maxCacheMb MB',
                      currentValue: maxCacheMb,
                      options: const [
                        SettingsOption(
                          100,
                          '100 MB',
                          'Compact cache for limited storage',
                        ),
                        SettingsOption(
                          250,
                          '250 MB (Recommended)',
                          'Balanced size for smooth browsing',
                        ),
                        SettingsOption(
                          500,
                          '500 MB',
                          'Large cache for extensive browsing',
                        ),
                        SettingsOption(
                          1000,
                          '1 GB',
                          'Maximum cache size for heavy libraries',
                        ),
                      ],
                      isFirst: true,
                      isLast: false,
                      onSelected: (val) async {
                        await _prefs.setMaxImageCacheMb(val);
                        await _cacheService.enforceCacheLimit();
                        await _loadCacheSize();
                        setState(() {});
                      },
                    ),
                    const SizedBox(height: 2),
                    SettingsActionTile(
                      icon: Icons.cleaning_services_rounded,
                      color: cat.appearance,
                      title: 'Clear Image Cache',
                      subtitle: cacheSizeText,
                      isFirst: false,
                      isLast: false,
                      onTap: _confirmClearCache,
                    ),
                    const SizedBox(height: 2),
                    SettingsActionTile(
                      icon: Icons.download_done_rounded,
                      color: cat.downloads,
                      title: 'Offline Downloads',
                      subtitle: downloadsSubtitle,
                      isFirst: false,
                      isLast: true,
                      onTap: _openDownloads,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              const SettingsSectionHeader('Data & Reset'),
              Padding(
                padding: kSettingsHorizontalPadding,
                child: Column(
                  children: [
                    SettingsActionTile(
                      icon: Icons.history_toggle_off_rounded,
                      color: Colors.amber.shade700,
                      title: 'Clear Watch History',
                      subtitle: 'Reset playback progress and continue watching',
                      isFirst: true,
                      isLast: false,
                      onTap: _confirmClearHistory,
                    ),
                    if (allDownloads.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      SettingsActionTile(
                        icon: Icons.delete_sweep_rounded,
                        color: Theme.of(context).colorScheme.error,
                        title: 'Delete All Offline Episodes',
                        subtitle:
                            'Free ${ImageCacheService.formatBytes(totalDownloadBytes)} across ${allDownloads.map((e) => e.anime.id).toSet().length} anime',
                        isFirst: false,
                        isLast: false,
                        onTap: () => _confirmDeleteAllDownloads(
                          allDownloads,
                          totalDownloadBytes,
                        ),
                      ),
                    ],
                    const SizedBox(height: 2),
                    SettingsActionTile(
                      icon: Icons.restart_alt_rounded,
                      color: Theme.of(context).colorScheme.error,
                      title: 'Reset Settings to Default',
                      subtitle:
                          'Revert appearance, playback, content & notification settings',
                      isFirst: false,
                      isLast: true,
                      onTap: _confirmResetSettings,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

