import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'package:aniways/core/database/repositories/download_repository.dart';
import 'package:aniways/core/network/network_utils.dart';
import 'package:aniways/core/responsive.dart';
import 'package:aniways/core/services/download_manager.dart';
import 'package:aniways/core/widgets/aniways_snackbar.dart';
import 'package:aniways/navigation/main_navigation.dart';
import 'package:aniways/screens/downloads/downloads_screen.dart';
import 'package:aniways/screens/settings_screen.dart';

/// Root-level Dynamic Island-style pill overlay that unifies background
/// connectivity/download status with transient [AniwaysSnackBar] action toasts
/// on a single horizontal row.
class GlobalStatusPillOverlay extends StatelessWidget {
  const GlobalStatusPillOverlay({
    super.key,
    required this.hasRootOverlayRoute,
    required this.navigatorKey,
  });

  final ValueNotifier<bool> hasRootOverlayRoute;
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  Widget build(BuildContext context) {
    final parentTheme = Theme.of(context);
    final viewBottom = MediaQuery.viewPaddingOf(context).bottom;

    return StreamBuilder<List<DownloadItem>>(
      stream: DownloadRepository.instance.watchAllDownloads(),
      builder: (context, dlSnap) {
        final allItems = dlSnap.data ?? const <DownloadItem>[];
        final hasDownloads = allItems.any(
          (item) => item.episode.status == DownloadStatus.completed,
        );
        final downloadingItem =
            allItems
                .where((i) => i.episode.status == DownloadStatus.downloading)
                .firstOrNull ??
            allItems
                .where((i) => i.episode.status == DownloadStatus.queued)
                .firstOrNull;
        final activeQueueCount = allItems
            .where(
              (i) =>
                  i.episode.status == DownloadStatus.downloading ||
                  i.episode.status == DownloadStatus.queued,
            )
            .length;

        return ListenableBuilder(
          listenable: Listenable.merge([
            NetworkUtils().isOnlineNotifier,
            NetworkUtils().showBackOnlineNotifier,
            MainNavigation.navPillVisible,
            MainNavigation.detailsPillDepth,
            MainNavigation.activeAnimeDetailsId,
            MainNavigation.activeDetailsTheme,
            MainNavigation.downloadsScreenDepth,
            MainNavigation.embeddedDownloadsOpen,
            MainNavigation.activeTabNotifier,
            MainNavigation.activePopupDepth,
            MainNavigation.hideNavRail,
            AniwaysSnackBar.activeToastNotifier,
            hasRootOverlayRoute,
          ]),
          builder: (context, _) {
            final onDownloads =
                MainNavigation.downloadsScreenDepth.value > 0 ||
                (MainNavigation.embeddedDownloadsOpen.value &&
                    MainNavigation.activeTabNotifier.value == 3 &&
                    !hasRootOverlayRoute.value);
            final useDetailsTheme =
                MainNavigation.detailsPillDepth.value > 0 &&
                !hasRootOverlayRoute.value &&
                !onDownloads;
            final theme =
                (useDetailsTheme
                    ? MainNavigation.activeDetailsTheme.value
                    : null) ??
                parentTheme;
            final cs = theme.colorScheme;
            final isDark = theme.brightness == Brightness.dark;
            final primary = cs.primary;
            final isPureBlack =
                isDark &&
                (cs.surface == const Color(0xFF000000) ||
                    theme.scaffoldBackgroundColor == const Color(0xFF000000));
            final pillBg = isPureBlack
                ? Color.alphaBlend(
                    primary.withValues(alpha: 0.10),
                    const Color(0xFF202024),
                  )
                : Color.alphaBlend(
                    primary.withValues(alpha: isDark ? 0.22 : 0.14),
                    isDark ? const Color(0xFF1E1E22) : const Color(0xFFE4E4E8),
                  );
            final borderColor = Color.alphaBlend(
              primary.withValues(alpha: isDark ? 0.32 : 0.24),
              cs.outlineVariant,
            ).withValues(alpha: isDark ? 0.35 : 0.45);

            final isOnline = NetworkUtils().isOnlineNotifier.value;
            final showBackOnline = NetworkUtils().showBackOnlineNotifier.value;
            final viewingSameAnime =
                downloadingItem != null &&
                MainNavigation.activeAnimeDetailsId.value ==
                    downloadingItem.anime.id;
            final showDownloading =
                isOnline &&
                !showBackOnline &&
                downloadingItem != null &&
                !viewingSameAnime &&
                !onDownloads;
            final hasPopup = MainNavigation.activePopupDepth.value > 0;
            final hasStatusPill =
                (!isOnline || showBackOnline || showDownloading) &&
                !MainNavigation.hideNavRail.value &&
                !hasPopup;
            final toast = AniwaysSnackBar.activeToastNotifier.value;
            final hasToast = toast != null;
            final hide = !hasStatusPill && !hasToast;

            final navPillShowing =
                (MainNavigation.navPillVisible.value &&
                    !hasRootOverlayRoute.value) ||
                MainNavigation.detailsPillDepth.value > 0;
            final keyboardBottom = MediaQuery.viewInsetsOf(context).bottom;
            final baseBottom = navPillShowing
                ? kNavBarBottomMargin + kNavBarHeight + 10
                : kNavBarBottomMargin;
            final extraToastBottom = hasToast ? toast.extraBottomMargin : 0.0;
            final bottomPos =
                baseBottom +
                extraToastBottom +
                (keyboardBottom > viewBottom ? keyboardBottom : viewBottom);

            final frostedBg = pillBg.withValues(alpha: isDark ? 0.72 : 0.78);
            final pillShadows = [
              BoxShadow(
                color: primary.withValues(alpha: isDark ? 0.18 : 0.10),
                blurRadius: 18,
                spreadRadius: 1,
                offset: const Offset(0, 4),
              ),
            ];
            BoxDecoration pillDecoration() => BoxDecoration(
              color: frostedBg,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: borderColor, width: 0.9),
            );

            final VoidCallback? statusTap =
                ((!isOnline && hasDownloads) || showDownloading)
                ? () {
                    final isWide = context.layoutSize.atLeast(
                      WindowSize.expanded,
                    );
                    if (isWide) {
                      SettingsScreen.requestOpenDownloads();
                      navigatorKey.currentState?.popUntil((r) => r.isFirst);
                      MainNavigation.switchToTab(3, popToRoot: true);
                    } else {
                      navigatorKey.currentState?.push(
                        MaterialPageRoute(
                          builder: (_) => const DownloadsScreen(),
                        ),
                      );
                    }
                  }
                : null;

            return AnimatedPositioned(
              duration: const Duration(milliseconds: 240),
              curve: Curves.fastOutSlowIn,
              bottom: (bottomPos - 24).clamp(0.0, double.infinity),
              left: 0,
              right: 0,
              child: AnimatedSlide(
                duration: const Duration(milliseconds: 240),
                curve: Curves.fastOutSlowIn,
                offset: hide ? const Offset(0, 1.8) : Offset.zero,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 200),
                  opacity: hide ? 0.0 : 1.0,
                  child: IgnorePointer(
                    ignoring: hide,
                    child: Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            flex: hasToast ? 1 : 0,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth:
                                    (MediaQuery.sizeOf(context).width -
                                            (hasStatusPill ? 50 : 0))
                                        .clamp(0.0, double.infinity),
                              ),
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 240),
                                switchInCurve: Curves.easeOutCubic,
                                switchOutCurve: Curves.easeInCubic,
                                transitionBuilder: (child, anim) =>
                                    FadeTransition(
                                      opacity: anim,
                                      child: SizeTransition(
                                        axis: Axis.horizontal,
                                        sizeFactor: anim,
                                        alignment: Alignment.centerLeft,
                                        child: child,
                                      ),
                                    ),
                                child: hasToast
                                    ? Padding(
                                        key: ValueKey('toast-${toast.id}'),
                                        padding: EdgeInsets.fromLTRB(
                                          16,
                                          16,
                                          hasStatusPill ? 8 : 16,
                                          24,
                                        ),
                                        child: _ToastPill(
                                          data: toast,
                                          decoration: pillDecoration(),
                                          shadows: pillShadows,
                                          colorScheme: cs,
                                          primary: primary,
                                        ),
                                      )
                                    : const SizedBox.shrink(
                                        key: ValueKey('no-toast'),
                                      ),
                              ),
                            ),
                          ),
                          if (hasStatusPill)
                            Flexible(
                              flex: hasToast ? 0 : 1,
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  hasToast ? 0 : 16,
                                  16,
                                  16,
                                  24,
                                ),
                                child: _StatusPill(
                                  compact: hasToast,
                                  decoration: pillDecoration(),
                                  shadows: pillShadows,
                                  colorScheme: cs,
                                  primary: primary,
                                  isOnline: isOnline,
                                  showBackOnline: showBackOnline,
                                  hasDownloads: hasDownloads,
                                  showDownloading: showDownloading,
                                  downloadingItem: downloadingItem,
                                  activeQueueCount: activeQueueCount,
                                  onTap: statusTap,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _FrostedPillShell extends StatelessWidget {
  const _FrostedPillShell({
    required this.decoration,
    required this.shadows,
    required this.onTap,
    required this.child,
  });

  final BoxDecoration decoration;
  final List<BoxShadow> shadows;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(28);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: shadows,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: DecoratedBox(
            decoration: decoration,
            child: Material(
              color: Colors.transparent,
              borderRadius: borderRadius,
              child: InkWell(
                borderRadius: borderRadius,
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 34),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.compact,
    required this.decoration,
    required this.shadows,
    required this.colorScheme,
    required this.primary,
    required this.isOnline,
    required this.showBackOnline,
    required this.hasDownloads,
    required this.showDownloading,
    required this.downloadingItem,
    required this.activeQueueCount,
    required this.onTap,
  });

  final bool compact;
  final BoxDecoration decoration;
  final List<BoxShadow> shadows;
  final ColorScheme colorScheme;
  final Color primary;
  final bool isOnline;
  final bool showBackOnline;
  final bool hasDownloads;
  final bool showDownloading;
  final DownloadItem? downloadingItem;
  final int activeQueueCount;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDownloadingMode =
        showDownloading ||
        (isOnline && !showBackOnline && downloadingItem != null);

    final Widget leadingIcon = isDownloadingMode
        ? _DownloadSpinner(item: downloadingItem!, color: primary)
        : (isOnline && showBackOnline)
        ? Icon(Icons.wifi_rounded, size: 16, color: Colors.green.shade400)
        : Icon(Icons.wifi_off_rounded, size: 16, color: colorScheme.error);

    return _FrostedPillShell(
      decoration: decoration,
      shadows: shadows,
      onTap: onTap,
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.symmetric(horizontal: compact ? 9 : 14, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            leadingIcon,
            Flexible(
              child: AnimatedSize(
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                alignment: Alignment.centerLeft,
                child: compact
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: isDownloadingMode
                            ? _DownloadProgressLabel(
                                item: downloadingItem!,
                                activeQueueCount: activeQueueCount,
                                colorScheme: colorScheme,
                                primary: primary,
                              )
                            : isOnline && showBackOnline
                            ? Text(
                                'Back online',
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: colorScheme.onSurface,
                                  decoration: TextDecoration.none,
                                ),
                              )
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    "You're offline",
                                    maxLines: 1,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: colorScheme.onSurface,
                                      decoration: TextDecoration.none,
                                    ),
                                  ),
                                  if (hasDownloads) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colorScheme.primaryContainer,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text(
                                        'Downloads',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: colorScheme.onPrimaryContainer,
                                          decoration: TextDecoration.none,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DownloadSpinner extends StatelessWidget {
  const _DownloadSpinner({required this.item, required this.color});

  final DownloadItem item;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, double>>(
      valueListenable: DownloadManager.instance.progressNotifier,
      builder: (context, progMap, _) {
        final dlKey = DownloadManager.taskKey(
          item.anime.id,
          item.episode.episodeNumber,
          item.episode.audio,
        );
        final dlFrac = progMap[dlKey] ?? item.progress;
        return SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(
            value: dlFrac > 0 ? dlFrac : null,
            padding: EdgeInsets.zero,
            strokeWidth: 2.5,
            strokeCap: StrokeCap.round,
            color: color,
          ),
        );
      },
    );
  }
}

class _DownloadProgressLabel extends StatelessWidget {
  const _DownloadProgressLabel({
    required this.item,
    required this.activeQueueCount,
    required this.colorScheme,
    required this.primary,
  });

  final DownloadItem item;
  final int activeQueueCount;
  final ColorScheme colorScheme;
  final Color primary;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, double>>(
      valueListenable: DownloadManager.instance.progressNotifier,
      builder: (context, progMap, _) {
        final dlKey = DownloadManager.taskKey(
          item.anime.id,
          item.episode.episodeNumber,
          item.episode.audio,
        );
        final dlFrac = progMap[dlKey] ?? item.progress;
        final dlPct = (dlFrac * 100).round();
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, anim) =>
                    FadeTransition(opacity: anim, child: child),
                child: Text(
                  '${item.anime.title} · EP ${item.episode.episodeNumber}',
                  key: ValueKey(dlKey),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '$dlPct%${activeQueueCount > 1 ? ' (+${activeQueueCount - 1})' : ''}',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: primary,
                decoration: TextDecoration.none,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ToastPill extends StatelessWidget {
  const _ToastPill({
    required this.data,
    required this.decoration,
    required this.shadows,
    required this.colorScheme,
    required this.primary,
  });

  final AniwaysToastData data;
  final BoxDecoration decoration;
  final List<BoxShadow> shadows;
  final ColorScheme colorScheme;
  final Color primary;

  @override
  Widget build(BuildContext context) {
    final Color accent =
        data.customAccent ??
        switch (data.variant) {
          AniwaysSnackBarVariant.success => Colors.green.shade400,
          AniwaysSnackBarVariant.error => colorScheme.error,
          AniwaysSnackBarVariant.info => primary,
        };
    final IconData leadIcon =
        data.icon ??
        switch (data.variant) {
          AniwaysSnackBarVariant.success => Icons.check_circle_rounded,
          AniwaysSnackBarVariant.error => Icons.error_outline_rounded,
          AniwaysSnackBarVariant.info => Icons.info_outline_rounded,
        };

    return _FrostedPillShell(
      decoration: decoration,
      shadows: shadows,
      onTap: AniwaysSnackBar.dismissCurrent,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(leadIcon, size: 15, color: accent),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                data.message,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: colorScheme.onSurface,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
            if (data.actionLabel != null && data.onAction != null) ...[
              const SizedBox(width: 8),
              GestureDetector(
                onTap: () {
                  AniwaysSnackBar.dismissCurrent();
                  data.onAction!();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    data.actionLabel!,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: accent,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

