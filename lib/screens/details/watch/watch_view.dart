import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:aniways/core/constants.dart';
import 'package:aniways/core/helpers.dart';
import 'package:aniways/core/network/anilist_service.dart';
import 'package:aniways/core/network/extractor_service.dart';
import 'package:aniways/core/responsive.dart';
import 'package:aniways/core/database/repositories/download_repository.dart';
import 'package:aniways/core/services/download_manager.dart';
import 'package:aniways/core/services/image_cache_service.dart';
import 'package:aniways/core/storage/shared_preferences_service.dart';
import 'package:aniways/core/widgets/anime_states.dart';
import 'package:aniways/core/widgets/aniways_loading_indicator.dart';
import 'package:aniways/core/widgets/aniways_snackbar.dart';
import 'package:aniways/core/widgets/one_ui_bottom_sheet.dart';
import 'package:aniways/models/anime_details.dart';
import 'package:aniways/models/anime_media.dart';
import 'package:aniways/navigation/main_navigation.dart' show pushFullScreen;
import 'package:aniways/providers/watch_provider.dart';
import 'package:aniways/screens/downloads/downloads_screen.dart';
import 'package:aniways/screens/details/watch/widgets/stream_audio_download_sheet.dart';
import 'package:aniways/screens/home/home_section.dart' show SectionHeader;
import 'package:aniways/screens/settings/extensions/extensions_screen.dart';

import 'anime_player_screen.dart';
import 'episode_grid.dart';
import 'watch_settings_sheet.dart';

// ═════════════════════════════════════════════════════════════════════════
// WatchView
// ═════════════════════════════════════════════════════════════════════════

class WatchView extends StatefulWidget {
  const WatchView({
    super.key,
    required this.anime,
    required this.accent,
    required this.bottom,
    this.embedded = false,
    this.details,
  });

  final AnimeMedia anime;
  final Color accent;
  final double bottom;
  final bool embedded;
  final AnimeDetails? details;

  @override
  State<WatchView> createState() => _WatchViewState();
}

class _WatchViewState extends State<WatchView> {
  AnimeDetails? _resolvedDetails;

  @override
  void initState() {
    super.initState();
    _resolvedDetails = widget.details;
    if (_resolvedDetails == null) {
      _fetchDetailsIfNeeded();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final wp = context.read<WatchProvider>();
        if (wp.currentProviderEpisodes == null &&
            (wp.state == WatchState.loading ||
                wp.state == WatchState.error ||
                (wp.state == WatchState.noExtensions &&
                    wp.hasExtensionsInstalled))) {
          wp.init(widget.anime, accent: widget.accent);
        }
      }
    });
  }

  Future<void> _fetchDetailsIfNeeded() async {
    try {
      final raw = await anilistService.details(widget.anime.id);
      if (mounted) {
        setState(() {
          _resolvedDetails = AnimeDetails.fromJson(raw);
        });
      }
    } catch (_) {}
  }

  @override
  void didUpdateWidget(WatchView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.details != oldWidget.details && widget.details != null) {
      setState(() => _resolvedDetails = widget.details);
    }
    if (widget.accent != oldWidget.accent) {
      context.read<WatchProvider>().accentColor = widget.accent;
    }
  }

  @override
  Widget build(BuildContext context) {
    final wp = context.watch<WatchProvider>();
    final isWide = context.hasSideNav;
    final top = widget.embedded
        ? MediaQuery.paddingOf(context).top
        : MediaQuery.paddingOf(context).top + 56;
    final inset = widget.embedded ? 16.0 : pageInset(context);
    final effectiveDetails = _resolvedDetails ?? widget.details;

    if (isWide && !widget.embedded) {
      return _WideTwoPaneLayout(
        wp: wp,
        anime: widget.anime,
        details: effectiveDetails,
        accent: widget.accent,
        bottom: widget.bottom,
        top: top,
        inset: inset,
      );
    }

    return _MobilePinnedLayout(
      wp: wp,
      anime: widget.anime,
      details: effectiveDetails,
      accent: widget.accent,
      bottom: widget.embedded ? 16.0 : widget.bottom,
      top: top,
      inset: inset,
      embedded: widget.embedded,
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════
// Mobile Pinned Layout (Pinned 16:9 Player at Top, Scrollable List Below)
// ═════════════════════════════════════════════════════════════════════════

class _MobilePinnedLayout extends StatelessWidget {
  const _MobilePinnedLayout({
    required this.wp,
    required this.anime,
    required this.accent,
    required this.bottom,
    required this.top,
    required this.inset,
    this.embedded = false,
    this.details,
  });

  final WatchProvider wp;
  final AnimeMedia anime;
  final AnimeDetails? details;
  final Color accent;
  final double bottom;
  final double top;
  final double inset;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final screenH = MediaQuery.sizeOf(context).height;
    final playerMaxH = embedded
        ? null
        : (isLandscape ? (screenH * 0.52).clamp(140.0, 220.0) : null);
    final effectiveTop = embedded
        ? top + 8.0
        : (isLandscape ? 4.0 : top + 16.0);

    // ── When no extensions are installed or active: Show Official Streams & Extensions tile ──
    if (wp.state == WatchState.noExtensions ||
        (!wp.hasExtensionsInstalled &&
            wp.episodes.isEmpty &&
            wp.state != WatchState.upcoming)) {
      return _NoExtensionsWatchView(
        anime: anime,
        details: details,
        accent: accent,
        inset: inset,
        bottom: bottom,
        top: effectiveTop,
        hasInstalled: wp.hasExtensionsInstalled,
        onRetry: wp.retry,
      );
    }

    return Stack(
      children: [
        Column(
          children: [
            SizedBox(height: effectiveTop),

            // ── Pinned 16:9 Player Container ──
            if (playerMaxH != null)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: playerMaxH),
                child: _VideoPlayerArea(
                  wp: wp,
                  anime: anime,
                  accent: accent,
                  inset: inset,
                ),
              )
            else
              _VideoPlayerArea(
                wp: wp,
                anime: anime,
                accent: accent,
                inset: inset,
              ),

            // ── Fallback / Transient Notice ──
            if (wp.statusNotice != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: cs.onPrimaryContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        wp.statusNotice!,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: cs.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // ── Controls & Filters Bar ──
            if (wp.episodes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 6),
                child: _FilterToolbar(wp: wp, accent: accent),
              ),

            // ── Lazy Scrollable Episode List Section ──
            Expanded(child: _buildEpisodeBody(context, cs)),
          ],
        ),
      ],
    );
  }

  Widget _buildEpisodeBody(BuildContext context, ColorScheme cs) {
    if (wp.state == WatchState.loading || wp.state == WatchState.idle) {
      return _EpisodeLoadingSkeleton(bottom: bottom);
    }

    if (wp.state == WatchState.error && wp.episodes.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: ErrorCard(
            message: wp.errorMessage ?? 'Failed to connect to video providers.',
            onRetry: wp.retry,
          ),
        ),
      );
    }

    return EpisodeViewSection(
      wp: wp,
      anime: anime,
      accent: accent,
      bottom: bottom,
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════
// Wide Two-Pane Layout (Tablet & Desktop)
// ═════════════════════════════════════════════════════════════════════════

class _WideTwoPaneLayout extends StatelessWidget {
  const _WideTwoPaneLayout({
    required this.wp,
    required this.anime,
    required this.accent,
    required this.bottom,
    required this.top,
    required this.inset,
    this.details,
  });

  final WatchProvider wp;
  final AnimeMedia anime;
  final AnimeDetails? details;
  final Color accent;
  final double bottom;
  final double top;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final effectiveTop = isLandscape ? 8.0 : top + 16.0;
    final effectiveBottom = isLandscape ? 8.0 : bottom;

    // ── When no extensions are installed or active: Show Official Streams & Extensions tile ──
    if (wp.state == WatchState.noExtensions ||
        (!wp.hasExtensionsInstalled &&
            wp.episodes.isEmpty &&
            wp.state != WatchState.upcoming)) {
      return _NoExtensionsWatchView(
        anime: anime,
        details: details,
        accent: accent,
        inset: inset,
        bottom: effectiveBottom,
        top: effectiveTop,
        hasInstalled: wp.hasExtensionsInstalled,
        onRetry: wp.retry,
        isWide: true,
      );
    }

    return Stack(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            inset,
            effectiveTop,
            inset,
            effectiveBottom,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── Left Pane: Video Player + Episode Details (Flex: 1) ──
              Expanded(
                flex: 1,
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _VideoPlayerArea(
                        wp: wp,
                        anime: anime,
                        accent: accent,
                        inset: 0,
                      ),
                      const SizedBox(height: 16),
                      if (wp.currentEpisode != null) ...[
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: accent.withValues(alpha: 0.4),
                                ),
                              ),
                              child: Text(
                                'EP ${wp.currentEpisode!.number}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: accent,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                wp.currentEpisode!.title,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (wp.currentEpisode!.description != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            wp.currentEpisode!.description!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),

              const SizedBox(width: 24),

              // ── Right Pane: Filters & Episode List (Flex: 1) ──
              Expanded(
                flex: 1,
                child: Container(
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: cs.outlineVariant.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (wp.episodes.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 12, bottom: 8),
                          child: _FilterToolbar(wp: wp, accent: accent),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: SectionHeader(
                            title: 'Episodes (${wp.episodes.length})',
                            icon: Icons.video_library_rounded,
                            color: accent,
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      Expanded(
                        child:
                            (wp.state == WatchState.loading ||
                                wp.state == WatchState.idle)
                            ? _EpisodeLoadingSkeleton(bottom: bottom)
                            : (wp.state == WatchState.error &&
                                      wp.episodes.isEmpty
                                  ? Center(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 24,
                                        ),
                                        child: ErrorCard(
                                          message: wp.errorMessage ?? 'Failed to connect to video providers.',
                                          onRetry: wp.retry,
                                        ),
                                      ),
                                    )
                                  : EpisodeViewSection(
                                      wp: wp,
                                      anime: anime,
                                      accent: accent,
                                      bottom: 16,
                                      isEmbeddedInTwoPane: true,
                                    )),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════
// 16:9 Video Area
// ═════════════════════════════════════════════════════════════════════════

class _VideoPlayerArea extends StatelessWidget {
  const _VideoPlayerArea({
    required this.wp,
    required this.anime,
    required this.accent,
    required this.inset,
  });

  final WatchProvider wp;
  final AnimeMedia anime;
  final Color accent;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isPlaying = wp.state == WatchState.playing;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: inset > 16 ? inset : 12),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: accent.withValues(
                alpha: isDark
                    ? (isPlaying ? 0.32 : 0.22)
                    : (isPlaying ? 0.20 : 0.12),
              ),
              blurRadius: 26,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              color: Colors.black,
              child: _HeroPreviewCard(wp: wp, anime: anime, accent: accent),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeroPreviewCard extends StatelessWidget {
  const _HeroPreviewCard({
    required this.wp,
    required this.anime,
    required this.accent,
  });

  final WatchProvider wp;
  final AnimeMedia anime;
  final Color accent;

  Future<void> _handlePlay(BuildContext context) async {
    HapticFeedback.heavyImpact();
    final ep =
        wp.currentEpisode ??
        (wp.episodes.isNotEmpty ? wp.episodes.first : null);
    if (ep == null) return;

    wp.playEpisode(ep, accent: accent, context: context);
    await AnimePlayerScreen.open(context, wp, anime: anime, accent: accent);
    if (context.mounted) {
      await wp.refreshWatchState();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ep =
        wp.currentEpisode ??
        (wp.episodes.isNotEmpty ? wp.episodes.first : null);
    final bgImage = ep?.image ?? anime.bannerUrl ?? anime.coverUrl;
    final isPlaying = wp.state == WatchState.playing;
    final isLoadingStream = wp.state == WatchState.loadingStream;
    final isLoadingEpisodes =
        wp.state == WatchState.loading || wp.state == WatchState.idle;
    final isEpisodesError = wp.state == WatchState.error && wp.episodes.isEmpty;
    final isNoExtensions = wp.state == WatchState.noExtensions;
    final isUpcoming = wp.state == WatchState.upcoming;
    final watchedPercent = ep != null ? wp.watchedPercentages[ep.number] : null;
    final epProgress = ep != null ? wp.episodeProgressMap[ep.number] : null;
    final hasProgress =
        epProgress != null &&
        epProgress.position > Duration.zero &&
        epProgress.duration > Duration.zero &&
        !epProgress.isCompleted;
    final progressTimeStr = hasProgress
        ? '${formatDuration(epProgress.position)} / ${formatDuration(epProgress.duration)}'
        : '';
    final isPartiallyWatched =
        watchedPercent != null &&
        watchedPercent > 0.01 &&
        watchedPercent < 0.90;
    final shouldResume = isPlaying || isPartiallyWatched;

    final onAccent =
        ThemeData.estimateBrightnessForColor(accent) == Brightness.dark
        ? Colors.white
        : Colors.black87;

    final String buttonLabel;
    if (ep != null) {
      if (shouldResume) {
        buttonLabel = 'Resume Episode ${ep.number}';
      } else {
        buttonLabel = 'Play Episode ${ep.number}';
      }
    } else if (isNoExtensions) {
      buttonLabel = !wp.hasExtensionsInstalled
          ? 'Install Extensions'
          : 'Enable Extensions';
    } else if (isUpcoming) {
      buttonLabel = 'Coming Soon';
    } else {
      buttonLabel = 'Play Now';
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: (isLoadingEpisodes || ep == null)
            ? (isNoExtensions
                  ? () async {
                      HapticFeedback.lightImpact();
                      await pushFullScreen(
                        context,
                        ExtensionsScreen(
                          initialTabIndex: !wp.hasExtensionsInstalled ? 1 : 0,
                        ),
                      );
                      wp.retry();
                    }
                  : (isEpisodesError
                        ? () => wp.init(anime, accent: accent)
                        : null))
            : () => _handlePlay(context),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (bgImage != null)
              CachedNetworkImage(
                imageUrl: bgImage,
                cacheManager: ImageCacheService.animeImageCache,
                fit: BoxFit.cover,
                placeholder: (_, _) =>
                    Container(color: const Color(0xFF16161A)),
                errorWidget: (_, _, _) =>
                    Container(color: const Color(0xFF16161A)),
              ),

            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.35),
                    Colors.black.withValues(alpha: 0.60),
                    Colors.black.withValues(alpha: 0.88),
                  ],
                ),
              ),
            ),

            Center(
              child: isLoadingEpisodes
                  ? AniwaysLoadingIndicator(
                      contained: true,
                      size: 46,
                      color: onAccent,
                      containerColor: accent,
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            constraints: const BoxConstraints(maxWidth: 240),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: accent,
                              borderRadius: BorderRadius.circular(40),
                              boxShadow: [
                                BoxShadow(
                                  color: accent.withValues(alpha: 0.45),
                                  blurRadius: 18,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isLoadingStream) ...[
                                  M3EProgressIndicator.circularWavy(
                                    size: 16,
                                    strokeWidth: 2.2,
                                    color: onAccent,
                                    showTrack: false,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      ep != null
                                          ? 'Loading EP ${ep.number}'
                                          : 'Loading...',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: onAccent,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.2,
                                      ),
                                    ),
                                  ),
                                ] else if (isNoExtensions) ...[
                                  Icon(
                                    !wp.hasExtensionsInstalled
                                        ? Icons.extension_rounded
                                        : Icons.tune_rounded,
                                    color: onAccent,
                                    size: 19,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      buttonLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: onAccent,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.2,
                                      ),
                                    ),
                                  ),
                                ] else if (isUpcoming) ...[
                                  Icon(
                                    Icons.schedule_rounded,
                                    color: onAccent,
                                    size: 19,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      buttonLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: onAccent,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.2,
                                      ),
                                    ),
                                  ),
                                ] else if (isEpisodesError) ...[
                                  Icon(
                                    Icons.refresh_rounded,
                                    color: onAccent,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      'Retry loading',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: onAccent,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.2,
                                      ),
                                    ),
                                  ),
                                ] else ...[
                                  Icon(
                                    Icons.play_arrow_rounded,
                                    color: onAccent,
                                    size: 24,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      buttonLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: onAccent,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.2,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (ep?.title != null) ...[
                            const SizedBox(height: 8),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: Text(
                                ep!.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
            ),

            // Time seen & duration badge on poster corner (bottom-right)
            if (progressTimeStr.isNotEmpty)
              Positioned(
                right: 12,
                bottom: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.50),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.12),
                      width: 0.5,
                    ),
                  ),
                  child: Text(
                    progressTimeStr,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              ),

            if (watchedPercent != null && watchedPercent > 0)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(20),
                  ),
                  child: LinearProgressIndicator(
                    value: watchedPercent,
                    minHeight: 4,
                    backgroundColor: Colors.white24,
                    valueColor: AlwaysStoppedAnimation<Color>(accent),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════
// Filter Toolbar (Sub/Dub, Provider, Settings, Search, Sort, Mode)
// ═════════════════════════════════════════════════════════════════════════

class _FilterToolbar extends StatelessWidget {
  const _FilterToolbar({required this.wp, required this.accent});

  final WatchProvider wp;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return SizedBox(
      width: double.infinity,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            // ── Sub / Dub Segmented Pill (only shown when both audios are available) ──
            if (wp.hasSub && wp.hasDub) ...[
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: cs.outlineVariant.withValues(alpha: 0.35),
                    width: 0.8,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _AudioOption(
                      label: 'Sub',
                      isSelected: wp.selectedAudio == StreamAudio.sub,
                      accent: accent,
                      onTap: () => wp.setAudio(StreamAudio.sub),
                    ),
                    _AudioOption(
                      label: 'Dub',
                      isSelected: wp.selectedAudio == StreamAudio.dub,
                      isEnabled: wp.hasDub,
                      accent: accent,
                      onTap: () => wp.setAudio(StreamAudio.dub),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
            ],

            // ── Provider Selector Pill ──
            if (wp.selectedProviderId != null)
              _ActionPill(
                icon: Icons.dns_rounded,
                label: wp.activeProviderDisplayName,
                accent: accent,
                onTap: () => WatchSettingsSheet.show(context, wp, accent),
              ),

            const SizedBox(width: 8),

            // ── Download Pill ──
            if (wp.allEpisodesForAudio.isNotEmpty) ...[
              _ActionPill(
                icon: Icons.download_rounded,
                label: 'Download',
                accent: accent,
                onTap: () => _showBatchDownloadSheet(context, wp, accent),
              ),
              const SizedBox(width: 8),
            ],

            // ── Sort Order Toggle (1->N vs N->1) ──
            IconButton(
              onPressed: () {
                HapticFeedback.selectionClick();
                wp.toggleSortOrder();
              },
              tooltip: wp.isReversed
                  ? 'Showing newest first'
                  : 'Showing oldest first',
              style: IconButton.styleFrom(
                backgroundColor: cs.surfaceContainerHighest,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: cs.outlineVariant.withValues(alpha: 0.35),
                    width: 0.8,
                  ),
                ),
              ),
              icon: Icon(
                wp.isReversed
                    ? Icons.arrow_downward_rounded
                    : Icons.arrow_upward_rounded,
                size: 20,
                color: cs.onSurface,
              ),
            ),

            const SizedBox(width: 8),

            // ── Layout Mode Toggle (List -> Cards -> Compact Numbers) ──
            IconButton(
              onPressed: () {
                HapticFeedback.selectionClick();
                wp.cycleViewMode();
              },
              tooltip: switch (wp.viewMode) {
                EpisodeViewMode.list => 'Layout: List (Tap for Card Grid)',
                EpisodeViewMode.cards =>
                  'Layout: Card Grid (Tap for Compact Grid)',
                EpisodeViewMode.compact =>
                  'Layout: Compact Numbers (Tap for List View)',
              },
              style: IconButton.styleFrom(
                backgroundColor: cs.surfaceContainerHighest,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: cs.outlineVariant.withValues(alpha: 0.35),
                    width: 0.8,
                  ),
                ),
              ),
              icon: Icon(
                switch (wp.viewMode) {
                  EpisodeViewMode.list => Icons.view_agenda_rounded,
                  EpisodeViewMode.cards => Icons.grid_view_rounded,
                  EpisodeViewMode.compact => Icons.apps_rounded,
                },
                size: 20,
                color: cs.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showBatchDownloadSheet(
    BuildContext context,
    WatchProvider wp,
    Color accent,
  ) async {
    final anime = wp.anime;
    if (anime == null) return;
    HapticFeedback.selectionClick();

    final existingRows = await DownloadRepository.instance.getAnimeDownloadRows(
      anime.id,
    );
    if (!context.mounted) return;

    final currentAudio = wp.selectedAudio.name;
    final currentAudioRows = existingRows
        .where((r) => r.audio == currentAudio)
        .toList();
    bool isTaken(String status) =>
        status == DownloadStatus.completed ||
        status == DownloadStatus.downloading ||
        status == DownloadStatus.queued;

    final takenAnyAudio = <int>{};
    final takenCurrentAudio = <int>{};
    final otherAudioLabel = <int, String>{};

    for (final row in existingRows) {
      if (!isTaken(row.status)) continue;
      takenAnyAudio.add(row.episodeNumber);
      if (row.audio == currentAudio) {
        takenCurrentAudio.add(row.episodeNumber);
      } else {
        otherAudioLabel[row.episodeNumber] = row.audio.toUpperCase();
      }
    }

    final allEps = wp.allEpisodesForAudio;
    final currentEp = wp.currentEpisode;
    final minEpNumber = currentEp?.number;
    final remainingUnwatched = allEps.where((e) {
      if (minEpNumber != null && e.number < minEpNumber) return false;
      final p = wp.watchedPercentages[e.number];
      final isWatched = p != null && p >= 0.90;
      return !isWatched && !takenAnyAudio.contains(e.number);
    }).toList();
    final nextThree = remainingUnwatched.take(3).toList();

    final EpisodeItem? targetEp;
    final String targetSubtitle;
    if (currentEp != null && !takenAnyAudio.contains(currentEp.number)) {
      targetEp = currentEp;
      targetSubtitle = 'Currently selected episode';
    } else if (remainingUnwatched.isNotEmpty) {
      targetEp = remainingUnwatched.first;
      targetSubtitle = currentEp != null
          ? 'Episode ${currentEp.number} already downloaded · Next available'
          : 'Next episode to download';
    } else if (currentEp != null &&
        !takenCurrentAudio.contains(currentEp.number) &&
        otherAudioLabel.containsKey(currentEp.number)) {
      targetEp = currentEp;
      targetSubtitle =
          'Already downloaded in ${otherAudioLabel[currentEp.number]} · Tap for ${currentAudio.toUpperCase()}';
    } else {
      targetEp = null;
      targetSubtitle = '';
    }

    await showOneUiBottomSheet<void>(
      context: context,
      useRootNavigator: false,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        final isDark = theme.brightness == Brightness.dark;
        final iconBg = accent.withValues(alpha: isDark ? 0.22 : 0.14);

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const OneUiDragHandle(margin: EdgeInsets.only(bottom: 14)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Download Episodes',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Audio: ${currentAudio.toUpperCase()} · Skips already downloaded episodes',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (targetEp == null && remainingUnwatched.isEmpty)
                  _DownloadSheetActionTile(
                    icon: Icons.download_done_rounded,
                    iconColor: accent,
                    iconBgColor: iconBg,
                    title: 'All caught up',
                    subtitle: 'All unwatched episodes are already downloaded or queued.',
                  ),
                if (targetEp != null) ...[
                  _DownloadSheetActionTile(
                    icon: Icons.download_rounded,
                    iconColor: accent,
                    iconBgColor: iconBg,
                    title: 'Download Episode ${targetEp.number}',
                    subtitle: targetSubtitle,
                    onTap: () async {
                      final epToQueue = targetEp!;
                      Navigator.of(ctx).pop();
                      final pick = await pickStreamAudioTracksForDownload(
                        context,
                        anime: anime,
                        episode: epToQueue,
                        audio: currentAudio,
                        preferredProviderId: wp.selectedProviderId,
                        watchProvider: wp,
                      );
                      if (!pick.proceed) return;
                      await DownloadManager.instance.enqueueEpisode(
                        anime: anime,
                        episodeNumber: epToQueue.number,
                        audio: currentAudio,
                        episodeTitle: epToQueue.title,
                        episodeThumbnail: epToQueue.image,
                        preferredProviderId: wp.selectedProviderId,
                        episodeIdHint: epToQueue.id,
                        selectedStreamAudios: pick.selectedTracks,
                      );
                      if (context.mounted) {
                        AniwaysSnackBar.show(
                          context,
                          message:
                              'Queued Episode ${epToQueue.number} for download',
                          icon: Icons.download_rounded,
                          customAccent: accent,
                        );
                      }
                    },
                  ),
                  const SizedBox(height: 4),
                ],
                if (nextThree.isNotEmpty) ...[
                  _DownloadSheetActionTile(
                    icon: Icons.playlist_add_rounded,
                    iconColor: accent,
                    iconBgColor: iconBg,
                    title: 'Next ${nextThree.length} unwatched',
                    subtitle:
                        'Episodes ${nextThree.map((e) => e.number).join(', ')}',
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      final pick = await pickStreamAudioTracksForDownload(
                        context,
                        anime: anime,
                        episode: nextThree.first,
                        audio: currentAudio,
                        preferredProviderId: wp.selectedProviderId,
                        watchProvider: wp,
                      );
                      if (!pick.proceed) return;
                      await DownloadManager.instance.enqueueBatch(
                        anime: anime,
                        episodes: nextThree,
                        audio: currentAudio,
                        preferredProviderId: wp.selectedProviderId,
                        selectedStreamAudios: pick.selectedTracks,
                      );
                      if (context.mounted) {
                        AniwaysSnackBar.show(
                          context,
                          message:
                              'Queued ${nextThree.length} episodes for download',
                          icon: Icons.download_rounded,
                          customAccent: accent,
                        );
                      }
                    },
                  ),
                  const SizedBox(height: 4),
                ],
                if (remainingUnwatched.isNotEmpty)
                  _DownloadSheetActionTile(
                    icon: Icons.download_for_offline_outlined,
                    iconColor: accent,
                    iconBgColor: iconBg,
                    title: 'All remaining (${remainingUnwatched.length})',
                    subtitle: 'Downloads sequentially in background',
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      final pick = await pickStreamAudioTracksForDownload(
                        context,
                        anime: anime,
                        episode: remainingUnwatched.first,
                        audio: currentAudio,
                        preferredProviderId: wp.selectedProviderId,
                        watchProvider: wp,
                      );
                      if (!pick.proceed) return;
                      await DownloadManager.instance.enqueueBatch(
                        anime: anime,
                        episodes: remainingUnwatched,
                        audio: currentAudio,
                        preferredProviderId: wp.selectedProviderId,
                        selectedStreamAudios: pick.selectedTracks,
                      );
                      if (context.mounted) {
                        AniwaysSnackBar.show(
                          context,
                          message:
                              'Queued ${remainingUnwatched.length} episodes for download',
                          icon: Icons.download_rounded,
                          customAccent: accent,
                        );
                      }
                    },
                  ),
                const Divider(height: 16),
                Builder(
                  builder: (context) {
                    final savedAudios = SharedPreferencesService()
                        .getPreferredDownloadStreamAudios(anime.id);
                    if (savedAudios == null || savedAudios.isEmpty) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: _DownloadSheetActionTile(
                        icon: Icons.audiotrack_outlined,
                        iconColor: accent,
                        iconBgColor: iconBg,
                        title: 'Download Audio: ${savedAudios.join(', ')}',
                        subtitle: 'Tap to clear remembered tracks for this anime',
                        onTap: () async {
                          await SharedPreferencesService()
                              .setPreferredDownloadStreamAudios(anime.id, null);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (context.mounted) {
                            AniwaysSnackBar.show(
                              context,
                              message:
                                  'Cleared remembered download audio for this anime',
                              icon: Icons.audiotrack_outlined,
                              customAccent: accent,
                            );
                          }
                        },
                      ),
                    );
                  },
                ),
                _DownloadSheetActionTile(
                  icon: Icons.folder_outlined,
                  iconColor: accent,
                  iconBgColor: iconBg,
                  title: 'View Downloads',
                  subtitle: 'Manage queue, progress & offline episodes',
                  onTap: () {
                    Navigator.of(ctx).pop();
                    pushFullScreen(context, const DownloadsScreen());
                  },
                ),
                if (currentAudioRows.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  _DownloadSheetActionTile(
                    icon: Icons.delete_sweep_outlined,
                    iconColor: cs.error,
                    iconBgColor: cs.error.withValues(
                      alpha: isDark ? 0.14 : 0.08,
                    ),
                    title:
                        'Remove all ${currentAudio.toUpperCase()} downloads (${currentAudioRows.length})',
                    titleColor: cs.error,
                    subtitle: 'Delete all offline episodes for this audio',
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      if (!context.mounted) return;
                      final count = currentAudioRows.length;
                      final confirmed = await showOneUiBottomSheet<bool>(
                        context: context,
                        showDragHandle: true,
                        topRadius: 28,
                        builder: (confirmCtx) {
                          final confirmCs = Theme.of(confirmCtx).colorScheme;
                          return SafeArea(
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(
                                20,
                                8,
                                20,
                                MediaQuery.viewPaddingOf(confirmCtx).bottom + 20,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    'Remove $count ${currentAudio.toUpperCase()} downloads?',
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'This will delete all offline episodes for this audio from your device.',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      color: confirmCs.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: OutlinedButton(
                                          onPressed: () =>
                                              Navigator.of(confirmCtx).pop(false),
                                          child: const Text('Cancel'),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: FilledButton(
                                          style: FilledButton.styleFrom(
                                            backgroundColor: confirmCs.error,
                                            foregroundColor: confirmCs.onError,
                                          ),
                                          onPressed: () =>
                                              Navigator.of(confirmCtx).pop(true),
                                          child: const Text('Remove'),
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
                      if (confirmed != true) return;
                      await DownloadManager.instance.deleteEpisodesDownloads(
                        anime.id,
                        currentAudioRows.map((r) => r.episodeNumber),
                        currentAudio,
                      );
                      if (context.mounted) {
                        AniwaysSnackBar.show(
                          context,
                          message:
                              'Removed all $count ${currentAudio.toUpperCase()} downloads',
                          icon: Icons.delete_sweep_outlined,
                          customAccent: accent,
                        );
                      }
                    },
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DownloadSheetActionTile extends StatelessWidget {
  const _DownloadSheetActionTile({
    required this.icon,
    required this.iconColor,
    required this.iconBgColor,
    required this.title,
    required this.subtitle,
    this.titleColor,
    this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBgColor;
  final String title;
  final String subtitle;
  final Color? titleColor;
  final VoidCallback? onTap;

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
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: iconBgColor,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: iconColor, size: 21),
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
              if (onTap != null)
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

class _EpisodeLoadingSkeleton extends StatelessWidget {
  const _EpisodeLoadingSkeleton({required this.bottom});

  final double bottom;

  Widget _pillSkeleton(Color bg, double width) {
    return Container(
      width: width,
      height: 34,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).colorScheme.surfaceContainerHigh;

    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.only(bottom: bottom + 24),
      children: [
        // Filter toolbar skeleton (Sub/Dub, Provider, Download, Sort)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 0, 6),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            child: Row(
              children: [
                _pillSkeleton(bg, 102),
                const SizedBox(width: 8),
                _pillSkeleton(bg, 112),
                const SizedBox(width: 8),
                _pillSkeleton(bg, 104),
                const SizedBox(width: 8),
                _pillSkeleton(bg, 36),
              ],
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Column(
            children: [
              AnimeTileSkeleton(isFirst: true),
              SizedBox(height: 8),
              AnimeTileSkeleton(),
              SizedBox(height: 8),
              AnimeTileSkeleton(),
              SizedBox(height: 8),
              AnimeTileSkeleton(isLast: true),
            ],
          ),
        ),
      ],
    );
  }
}

class _AudioOption extends StatelessWidget {
  const _AudioOption({
    required this.label,
    required this.isSelected,
    required this.accent,
    this.isEnabled = true,
    this.onTap,
  });

  final String label;
  final bool isSelected;
  final Color accent;
  final bool isEnabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return GestureDetector(
      onTap: isEnabled ? onTap : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? accent : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected
                ? cs.onPrimary
                : isEnabled
                ? cs.onSurface
                : cs.onSurface.withValues(alpha: 0.35),
            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}

class _ActionPill extends StatelessWidget {
  const _ActionPill({
    required this.icon,
    required this.label,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Material(
      color: cs.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        borderRadius: BorderRadius.circular(24),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: 0.35),
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: accent),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.expand_more_rounded,
                size: 16,
                color: cs.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════
// No Extensions Watch View: Official Streams & Community Extensions
// ═════════════════════════════════════════════════════════════════════════

class _NoExtensionsWatchView extends StatelessWidget {
  const _NoExtensionsWatchView({
    required this.anime,
    required this.details,
    required this.accent,
    required this.inset,
    required this.bottom,
    required this.top,
    required this.hasInstalled,
    required this.onRetry,
    this.isWide = false,
  });

  final AnimeMedia anime;
  final AnimeDetails? details;
  final Color accent;
  final double inset;
  final double bottom;
  final double top;
  final bool hasInstalled;
  final VoidCallback onRetry;
  final bool isWide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final links = details?.streamingLinks ?? const [];
    final effectiveHorizontal = isWide ? 0.0 : inset;

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        effectiveHorizontal,
        top,
        effectiveHorizontal,
        bottom + 32,
      ),
      children: [
        // ── Section 1: Where to Watch Officially ──
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.open_in_new_rounded, size: 20, color: accent),
                  const SizedBox(width: 8),
                  Text(
                    'Where to Watch Officially',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Licensed official streaming services for ${anime.title}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // ── Official Streaming Providers List ──
        if (links.isNotEmpty) ...[
          if (isWide)
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final link in links)
                  SizedBox(
                    width: 320,
                    child: _OfficialStreamingTile(link: link, accent: accent),
                  ),
              ],
            )
          else
            for (final link in links) ...[
              _OfficialStreamingTile(link: link, accent: accent),
              const SizedBox(height: 10),
            ],
        ] else if (details == null)
          // Shimmer / skeleton while loading AniList external links
          const Column(
            children: [
              AnimeTileSkeleton(isFirst: true),
              SizedBox(height: 8),
              AnimeTileSkeleton(isLast: true),
            ],
          )
        else
          // Empty state: No official streaming services cataloged on AniList
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.25),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    Icons.tv_off_rounded,
                    color: cs.onSurfaceVariant,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'No Official Streams Cataloged',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'AniList has no licensed streaming partners listed for this anime yet.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

        const SizedBox(height: 28),

        // ── Section 2: Community Extensions Tile ──
        _CommunityExtensionsCard(
          accent: accent,
          hasInstalled: hasInstalled,
          onRefresh: onRetry,
        ),
      ],
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════
// Official Streaming Provider Tile
// ═════════════════════════════════════════════════════════════════════════

class _OfficialStreamingTile extends StatelessWidget {
  const _OfficialStreamingTile({required this.link, required this.accent});

  final AnimeExternalLink link;
  final Color accent;

  static Color _resolveBrandColor(
    String site,
    String? hexColor,
    Color fallback,
  ) {
    final lower = site.toLowerCase();
    if (lower.contains('crunchyroll')) return const Color(0xFFF47521);
    if (lower.contains('netflix')) return const Color(0xFFE50914);
    if (lower.contains('hidive')) return const Color(0xFF00A3FF);
    if (lower.contains('disney')) return const Color(0xFF113CCF);
    if (lower.contains('hulu')) return const Color(0xFF1CE783);
    if (lower.contains('youtube') ||
        lower.contains('muse') ||
        lower.contains('ani-one')) {
      return const Color(0xFFFF0000);
    }
    if (lower.contains('bilibili')) return const Color(0xFF00A1D6);
    if (lower.contains('prime') || lower.contains('amazon')) {
      return const Color(0xFF00A8E1);
    }
    if (lower.contains('iqiyi')) return const Color(0xFF00C356);

    if (hexColor != null && hexColor.isNotEmpty) {
      final clean = hexColor.replaceAll('#', '').trim();
      if (clean.length == 6) {
        final val = int.tryParse('FF$clean', radix: 16);
        if (val != null) return Color(val);
      }
    }
    return fallback;
  }

  static IconData _resolveBrandIcon(String site) {
    final lower = site.toLowerCase();
    if (lower.contains('youtube') ||
        lower.contains('muse') ||
        lower.contains('ani-one')) {
      return Icons.play_arrow_rounded;
    }
    if (lower.contains('crunchyroll')) {
      return Icons.local_fire_department_rounded;
    }
    if (lower.contains('netflix')) return Icons.movie_rounded;
    if (lower.contains('hidive')) return Icons.live_tv_rounded;
    if (lower.contains('disney')) return Icons.stars_rounded;
    return Icons.tv_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final brandColor = _resolveBrandColor(link.site, link.color, accent);
    final iconData = _resolveBrandIcon(link.site);

    return Material(
      color: cs.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          HapticFeedback.lightImpact();
          try {
            final uri = Uri.parse(link.url);
            if (await canLaunchUrl(uri)) {
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            }
          } catch (_) {}
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: brandColor.withValues(alpha: isDark ? 0.22 : 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(iconData, color: brandColor, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      link.site,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      link.language != null && link.language!.isNotEmpty
                          ? 'Official Stream · ${link.language}'
                          : 'Official Streaming Partner',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: brandColor.withValues(alpha: isDark ? 0.20 : 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Watch',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: brandColor,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.launch_rounded, size: 12, color: brandColor),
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

// ═════════════════════════════════════════════════════════════════════════
// Community Extensions Promotion Card
// ═════════════════════════════════════════════════════════════════════════

class _CommunityExtensionsCard extends StatelessWidget {
  const _CommunityExtensionsCard({
    required this.accent,
    required this.hasInstalled,
    required this.onRefresh,
  });

  final Color accent;
  final bool hasInstalled;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(Icons.extension_rounded, color: accent, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Community Extensions',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Connect external content sources',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            hasInstalled
                ? 'Your installed source extensions are currently disabled. Enable a provider in Extension Settings to connect.'
                : '${AppConstants.appName} is an anime tracker and does not host or distribute media. You can install user-maintained community extensions to connect external source providers.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: cs.onSurface.withValues(alpha: 0.85),
              height: 1.45,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () async {
                    HapticFeedback.lightImpact();
                    await pushFullScreen(
                      context,
                      ExtensionsScreen(initialTabIndex: hasInstalled ? 0 : 1),
                    );
                    onRefresh();
                  },
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  icon: Icon(
                    hasInstalled ? Icons.tune_rounded : Icons.explore_rounded,
                    size: 18,
                  ),
                  label: Text(
                    hasInstalled ? 'Manage Extensions' : 'Explore Extensions',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  onRefresh();
                },
                tooltip: 'Refresh extensions',
                icon: const Icon(Icons.refresh_rounded, size: 20),
                style: IconButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
