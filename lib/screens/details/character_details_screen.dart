import 'package:flutter/material.dart';
import 'package:persistent_bottom_nav_bar_v2/persistent_bottom_nav_bar_v2.dart'
    show ItemConfig, NavBarConfig;

import 'package:aniways/core/network/anilist_service.dart';
import 'package:aniways/core/responsive.dart';
import 'package:aniways/core/storage/shared_preferences_service.dart';
import 'package:aniways/core/widgets/anime_card.dart';
import 'package:aniways/core/widgets/anime_states.dart';
import 'package:aniways/core/widgets/aniways_loading_indicator.dart';
import 'package:aniways/core/widgets/one_ui_scroll_view.dart';
import 'package:aniways/models/anime_details.dart';
import 'package:aniways/models/anime_media.dart';
import 'package:aniways/models/character_details.dart';
import 'package:aniways/navigation/main_navigation.dart'
    show
        MainNavigation,
        Style2PillNavBar,
        kNavBarBottomMargin,
        kNavBarHeight,
        kRailWidth;
import 'package:aniways/screens/details/anime_details_screen.dart';

/// Full-screen detail view for an anime character and their voice actor,
/// showing bios, metadata, anime appearances, and voice actor filmography.
class CharacterDetailsScreen extends StatefulWidget {
  const CharacterDetailsScreen({
    super.key,
    required this.character,
    this.initialTab = 0,
    this.heroTag,
    this.inheritedTheme,
  });

  final AnimeCharacter character;
  final int initialTab;
  final String? heroTag;
  final ThemeData? inheritedTheme;

  @override
  State<CharacterDetailsScreen> createState() => _CharacterDetailsScreenState();
}

class _CharacterDetailsScreenState extends State<CharacterDetailsScreen> {
  late int _tabIndex =
      widget.character.voiceActorId != null && widget.initialTab == 1 ? 1 : 0;

  bool _loading = true;
  Object? _error;
  CharacterAndStaffDetails? _details;
  bool _showSpoilers = false;
  bool _countedPillDepth = false;

  @override
  void initState() {
    super.initState();
    _syncPillDepth(
      widget.character.voiceActorId != null &&
          widget.character.voiceActorId! > 0,
    );
    _load();
  }

  @override
  void dispose() {
    if (_countedPillDepth) {
      _countedPillDepth = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final next = MainNavigation.detailsPillDepth.value - 1;
        MainNavigation.detailsPillDepth.value = next < 0 ? 0 : next;
      });
    }
    super.dispose();
  }

  void _syncPillDepth(bool shouldCount) {
    if (_countedPillDepth == shouldCount) return;
    _countedPillDepth = shouldCount;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (shouldCount) {
        MainNavigation.detailsPillDepth.value++;
      } else {
        final next = MainNavigation.detailsPillDepth.value - 1;
        MainNavigation.detailsPillDepth.value = next < 0 ? 0 : next;
      }
    });
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await anilistService.characterAndStaff(
        characterId: widget.character.id,
        staffId: widget.character.voiceActorId,
      );
      if (!mounted) return;
      final parsed = CharacterAndStaffDetails.fromAniList(raw);
      final hasVa =
          widget.character.voiceActorId != null &&
          widget.character.voiceActorId! > 0 &&
          parsed.staff != null;
      _syncPillDepth(hasVa);
      setState(() {
        _details = parsed;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _openAnime(AnimeMedia media) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => AnimeDetailsScreen(anime: media)));
  }

  void _openCharacter(StaffVoiceRole role) {
    if (role.characterId == null || role.characterId == widget.character.id) {
      return;
    }
    final staff = _details?.staff;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CharacterDetailsScreen(
          inheritedTheme: widget.inheritedTheme ?? Theme.of(context),
          character: AnimeCharacter(
            id: role.characterId!,
            name: role.characterName ?? 'Unknown',
            imageUrl: role.characterImageUrl,
            role: role.role,
            voiceActorId: staff?.id ?? widget.character.voiceActorId,
            voiceActor: staff?.name ?? widget.character.voiceActor,
            voiceActorNativeName:
                staff?.nativeName ?? widget.character.voiceActorNativeName,
            voiceActorImageUrl:
                staff?.imageUrl ?? widget.character.voiceActorImageUrl,
            voiceActorLanguage:
                staff?.language ?? widget.character.voiceActorLanguage,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final effectiveTheme = widget.inheritedTheme ?? Theme.of(context);
    return Theme(
      data: effectiveTheme,
      child: Builder(builder: (context) => _buildContent(context)),
    );
  }

  Widget _buildContent(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasVoiceActor =
        (widget.character.voiceActorId != null &&
            widget.character.voiceActorId! > 0) &&
        (_details == null || _details!.staff != null);
    final effectiveTabIndex = hasVoiceActor ? _tabIndex : 0;
    final inset = pageInset(context);
    final isWide = context.hasSideNav;
    final bottomPad = hasVoiceActor
        ? kNavBarHeight +
              kNavBarBottomMargin +
              MediaQuery.viewPaddingOf(context).bottom +
              24
        : MediaQuery.viewPaddingOf(context).bottom + 32;

    final charProfile = _details?.character;
    final staffProfile = _details?.staff;

    final screenTitle = effectiveTabIndex == 1 && hasVoiceActor
        ? 'Voice Actor'
        : 'Character';

    return Scaffold(
      body: Stack(
        children: [
          OneUiScrollView(
            title: screenTitle,
            horizontalPadding: 0,
            bottomPadding: bottomPad,
            children: [
              if (effectiveTabIndex == 0)
                _CharacterTabBody(
                  fallback: widget.character,
                  profile: charProfile,
                  loading: _loading,
                  error: _error,
                  showSpoilers: _showSpoilers,
                  horizontalInset: inset,
                  heroTag: widget.heroTag,
                  onToggleSpoilers: () =>
                      setState(() => _showSpoilers = !_showSpoilers),
                  onRetry: _load,
                  onTapVoiceActor: hasVoiceActor
                      ? () => setState(() => _tabIndex = 1)
                      : null,
                  onTapAnime: _openAnime,
                )
              else
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: inset),
                  child: _VoiceActorTabBody(
                    fallback: widget.character,
                    profile: staffProfile,
                    loading: _loading,
                    error: _error,
                    showSpoilers: _showSpoilers,
                    onToggleSpoilers: () =>
                        setState(() => _showSpoilers = !_showSpoilers),
                    onRetry: _load,
                    onTapAnime: _openAnime,
                    onTapCharacter: _openCharacter,
                  ),
                ),
              if (_error != null && _details == null) ...[
                const SizedBox(height: 16),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: inset),
                  child: ErrorCard(
                    message: 'Could not load full AniList details.',
                    onRetry: _load,
                  ),
                ),
              ],
            ],
          ),
          if (hasVoiceActor)
            Positioned(
              left: isWide ? kRailWidth : 0,
              right: 0,
              bottom:
                  kNavBarBottomMargin +
                  MediaQuery.viewPaddingOf(context).bottom,
              child: RepaintBoundary(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 230),
                    child: Style2PillNavBar(
                      navBarConfig: NavBarConfig(
                        selectedIndex: effectiveTabIndex,
                        items: [
                          ItemConfig(
                            icon: const Icon(Icons.person_rounded),
                            inactiveIcon: const Icon(
                              Icons.person_outline_rounded,
                            ),
                            title: 'Character',
                            iconSize: 21,
                            activeForegroundColor: cs.onPrimary,
                            inactiveForegroundColor: cs.onSurfaceVariant,
                            activeColorSecondary: cs.primary,
                            textStyle: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                          ItemConfig(
                            icon: const Icon(Icons.mic_rounded),
                            inactiveIcon: const Icon(Icons.mic_none_rounded),
                            title: 'Voice Actor',
                            iconSize: 21,
                            activeForegroundColor: cs.onPrimary,
                            inactiveForegroundColor: cs.onSurfaceVariant,
                            activeColorSecondary: cs.primary,
                            textStyle: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                        ],
                        onItemSelected: (idx) =>
                            setState(() => _tabIndex = idx),
                      ),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(50),
                        boxShadow: [
                          BoxShadow(
                            color: cs.primary.withValues(
                              alpha:
                                  Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? 0.20
                                  : 0.12,
                            ),
                            blurRadius: 18,
                            spreadRadius: 1,
                            offset: const Offset(0, 4),
                          ),
                        ],
                        border: Border.all(
                          color: cs.outlineVariant.withValues(
                            alpha:
                                Theme.of(context).brightness == Brightness.dark
                                ? 0.35
                                : 0.45,
                          ),
                          width: 0.9,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CharacterTabBody extends StatelessWidget {
  const _CharacterTabBody({
    required this.fallback,
    required this.profile,
    required this.loading,
    required this.error,
    required this.showSpoilers,
    required this.horizontalInset,
    this.heroTag,
    required this.onToggleSpoilers,
    required this.onRetry,
    this.onTapVoiceActor,
    required this.onTapAnime,
  });

  final AnimeCharacter fallback;
  final CharacterProfile? profile;
  final bool loading;
  final Object? error;
  final bool showSpoilers;
  final double horizontalInset;
  final String? heroTag;
  final VoidCallback onToggleSpoilers;
  final VoidCallback onRetry;
  final VoidCallback? onTapVoiceActor;
  final ValueChanged<AnimeMedia> onTapAnime;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final name = profile?.name ?? fallback.name;
    final nativeName = profile?.nativeName ?? fallback.nativeName;
    final imageUrl = profile?.imageUrl ?? fallback.imageUrl;
    final rawDesc = profile?.description ?? fallback.description ?? '';

    final chips = <(IconData, String)>[
      if (profile?.age != null && profile!.age!.trim().isNotEmpty)
        (Icons.cake_outlined, 'Age ${profile!.age!}'),
      if (profile?.gender != null && profile!.gender!.trim().isNotEmpty)
        (Icons.person_outline_rounded, profile!.gender!),
      if (profile?.dateOfBirth != null)
        (Icons.calendar_today_outlined, profile!.dateOfBirth!),
      if (profile?.bloodType != null && profile!.bloodType!.trim().isNotEmpty)
        (Icons.water_drop_outlined, 'Type ${profile!.bloodType!}'),
      if (profile?.favourites != null && profile!.favourites! > 0)
        (Icons.favorite_rounded, _formatCount(profile!.favourites!)),
    ];

    final hPad = EdgeInsets.symmetric(horizontal: horizontalInset);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: hPad,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _HeroHeader(
                heroTag: heroTag ?? 'character-${fallback.id}',
                imageUrl: imageUrl,
                title: name,
                nativeName: nativeName,
                alternatives: profile?.alternatives ?? const [],
                badge: fallback.roleLabel,
                highlightBadge: fallback.isMain,
                chips: chips,
              ),
              if (onTapVoiceActor != null && fallback.voiceActor != null) ...[
                const SizedBox(height: 12),
                Material(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: onTapVoiceActor,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(6, 5, 12, 5),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ClipOval(
                            child: SizedBox(
                              width: 26,
                              height: 26,
                              child: AnimeImage(
                                fallback.voiceActorImageUrl,
                                alignment: Alignment.topCenter,
                                cacheWidth: 96,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'Voiced by ${fallback.voiceActor!}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: cs.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: cs.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
              if (loading && profile == null) ...[
                const SizedBox(height: 28),
                const Center(child: AniwaysLoadingIndicator(size: 36)),
              ],
              if (rawDesc.trim().isNotEmpty) ...[
                const SizedBox(height: 20),
                _BioSection(
                  rawDescription: rawDesc,
                  showSpoilers: showSpoilers,
                  onToggleSpoilers: onToggleSpoilers,
                ),
              ],
            ],
          ),
        ),
        if (profile != null && profile!.appearances.isNotEmpty) ...[
          const SizedBox(height: 22),
          Padding(
            padding: hPad,
            child: _SectionTitle('Appears In (${profile!.appearances.length})'),
          ),
          const SizedBox(height: 10),
          ValueListenableBuilder<AnimeGridConfig>(
            valueListenable: SharedPreferencesService().gridLayoutNotifier,
            builder: (context, gridConfig, _) {
              final cardStyle = gridConfig.effectiveCardStyle;
              final rowHeight =
                  116 / kPosterAspect +
                  animeCardTextHeight(
                    context,
                    showTitle: gridConfig.showTitle,
                    showSubtitle: gridConfig.showSubtitle,
                    cardStyle: cardStyle,
                  );
              return SizedBox(
                height: rowHeight,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  clipBehavior: Clip.none,
                  padding: hPad,
                  itemCount: profile!.appearances.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final item = profile!.appearances[index];
                    return SizedBox(
                      width: 116,
                      child: AnimeCard(
                        anime: item.media,
                        width: 116,
                        heroPrefix: 'char-appears-${fallback.id}',
                        showScoreBadge: gridConfig.showScoreBadge,
                        showTitle: gridConfig.showTitle,
                        showSubtitle: gridConfig.showSubtitle,
                        cardStyle: cardStyle,
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}

class _VoiceActorTabBody extends StatelessWidget {
  const _VoiceActorTabBody({
    required this.fallback,
    required this.profile,
    required this.loading,
    required this.error,
    required this.showSpoilers,
    required this.onToggleSpoilers,
    required this.onRetry,
    required this.onTapAnime,
    required this.onTapCharacter,
  });

  final AnimeCharacter fallback;
  final StaffProfile? profile;
  final bool loading;
  final Object? error;
  final bool showSpoilers;
  final VoidCallback onToggleSpoilers;
  final VoidCallback onRetry;
  final ValueChanged<AnimeMedia> onTapAnime;
  final ValueChanged<StaffVoiceRole> onTapCharacter;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final name = profile?.name ?? fallback.voiceActor ?? 'Voice Actor';
    final nativeName = profile?.nativeName ?? fallback.voiceActorNativeName;
    final imageUrl = profile?.imageUrl ?? fallback.voiceActorImageUrl;
    final rawDesc = profile?.description ?? '';

    final chips = <(IconData, String)>[
      if (profile?.language != null || fallback.voiceActorLanguage != null)
        (
          Icons.translate_rounded,
          profile?.language ?? fallback.voiceActorLanguage!,
        ),
      if (profile?.homeTown != null && profile!.homeTown!.trim().isNotEmpty)
        (Icons.place_outlined, profile!.homeTown!),
      if (profile?.age != null) (Icons.cake_outlined, 'Age ${profile!.age}'),
      if (profile?.dateOfBirth != null)
        (Icons.calendar_today_outlined, profile!.dateOfBirth!),
      if (profile?.yearsActiveLabel != null)
        (Icons.work_outline_rounded, profile!.yearsActiveLabel!),
      if (profile?.bloodType != null && profile!.bloodType!.trim().isNotEmpty)
        (Icons.water_drop_outlined, 'Type ${profile!.bloodType!}'),
      if (profile?.favourites != null && profile!.favourites! > 0)
        (Icons.favorite_rounded, _formatCount(profile!.favourites!)),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _HeroHeader(
          imageUrl: imageUrl,
          title: name,
          nativeName: nativeName,
          alternatives: profile?.alternatives ?? const [],
          badge: profile?.language ?? fallback.voiceActorLanguage,
          highlightBadge: true,
          chips: chips,
        ),
        if (loading && profile == null) ...[
          const SizedBox(height: 28),
          const Center(child: AniwaysLoadingIndicator(size: 36)),
        ],
        if (rawDesc.trim().isNotEmpty) ...[
          const SizedBox(height: 20),
          _BioSection(
            rawDescription: rawDesc,
            showSpoilers: showSpoilers,
            onToggleSpoilers: onToggleSpoilers,
          ),
        ],
        if (profile != null && profile!.roles.isNotEmpty) ...[
          const SizedBox(height: 22),
          _SectionTitle('Voice Roles (${profile!.roles.length})'),
          const SizedBox(height: 10),
          for (int i = 0; i < profile!.roles.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            _VoiceRoleTile(
              role: profile!.roles[i],
              onTapAnime: () => onTapAnime(profile!.roles[i].media),
              onTapCharacter: profile!.roles[i].characterId != null
                  ? () => onTapCharacter(profile!.roles[i])
                  : null,
            ),
          ],
        ] else if (!loading && profile != null && profile!.roles.isEmpty) ...[
          const SizedBox(height: 20),
          Text(
            'No anime voice roles listed on AniList.',
            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}

class _HeroHeader extends StatelessWidget {
  const _HeroHeader({
    this.heroTag,
    required this.imageUrl,
    required this.title,
    required this.nativeName,
    required this.alternatives,
    required this.badge,
    required this.highlightBadge,
    required this.chips,
  });

  final String? heroTag;
  final String? imageUrl;
  final String title;
  final String? nativeName;
  final List<String> alternatives;
  final String? badge;
  final bool highlightBadge;
  final List<(IconData, String)> chips;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final poster = ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        width: 106,
        height: 152,
        child: AnimeImage(
          imageUrl,
          alignment: Alignment.topCenter,
          cacheWidth: 320,
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            heroTag != null
                ? Hero(
                    tag: heroTag!,
                    transitionOnUserGestures: true,
                    child: poster,
                  )
                : poster,
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (badge != null) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: highlightBadge
                            ? cs.primary
                            : cs.secondaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        badge!,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: highlightBadge
                              ? cs.onPrimary
                              : cs.onSecondaryContainer,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Text(
                    title,
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800, height: 1.15),
                  ),
                  if (nativeName != null && nativeName!.trim().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      nativeName!,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (alternatives.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      alternatives.take(3).join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant.withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        if (chips.isNotEmpty) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (icon, label) in chips)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 14, color: cs.primary),
                      const SizedBox(width: 5),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _VoiceRoleTile extends StatelessWidget {
  const _VoiceRoleTile({
    required this.role,
    required this.onTapAnime,
    required this.onTapCharacter,
  });

  final StaffVoiceRole role;
  final VoidCallback onTapAnime;
  final VoidCallback? onTapCharacter;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final anime = role.media;
    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: onTapAnime,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 46,
                        height: 64,
                        child: AnimeImage(anime.coverUrl, cacheWidth: 160),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            anime.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            [
                              if (anime.formatLabel != null &&
                                  anime.formatLabel!.isNotEmpty)
                                anime.formatLabel!,
                              if (anime.startDate?.year != null)
                                '${anime.startDate!.year}',
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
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
          ),
          if (role.characterName != null)
            InkWell(
              onTap: onTapCharacter,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 100),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            role.characterName!,
                            maxLines: 2,
                            textAlign: TextAlign.right,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                            ),
                          ),
                          if (role.roleLabel != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              role.roleLabel!,
                              style: TextStyle(
                                fontSize: 11,
                                color: cs.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 42,
                        height: 60,
                        child: AnimeImage(
                          role.characterImageUrl,
                          alignment: Alignment.topCenter,
                          cacheWidth: 150,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BioSection extends StatelessWidget {
  const _BioSection({
    required this.rawDescription,
    required this.showSpoilers,
    required this.onToggleSpoilers,
  });

  final String rawDescription;
  final bool showSpoilers;
  final VoidCallback onToggleSpoilers;

  static final RegExp _spoilerRe = RegExp(r'~!(.*?)!~', dotAll: true);
  static final RegExp _linkRe = RegExp(r'\[([^\]]+)\]\([^)]+\)');
  static final RegExp _htmlTagRe = RegExp(r'<[^>]+>');

  String _format(String raw) {
    var text = raw
        .replaceAll('<br>', '\n')
        .replaceAll('<br/>', '\n')
        .replaceAll('<br />', '\n')
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&#039;', "'");
    text = text.replaceAllMapped(
      _spoilerRe,
      (m) => showSpoilers ? (m.group(1) ?? '') : '[Spoiler hidden]',
    );
    text = text.replaceAllMapped(_linkRe, (m) => m.group(1) ?? '');
    text = text.replaceAll(_htmlTagRe, '');
    text = text.replaceAll('__', '').replaceAll('**', '');
    return text.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasSpoilers = _spoilerRe.hasMatch(rawDescription);
    final formatted = _format(rawDescription);
    if (formatted.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const _SectionTitle('About'),
            const Spacer(),
            if (hasSpoilers)
              TextButton.icon(
                onPressed: onToggleSpoilers,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: Icon(
                  showSpoilers
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_rounded,
                  size: 16,
                ),
                label: Text(
                  showSpoilers ? 'Hide spoilers' : 'Show spoilers',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          formatted,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.5,
            color: cs.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.9,
        color: Theme.of(context).colorScheme.primary,
      ),
    );
  }
}

String _formatCount(int n) {
  if (n >= 1000) {
    return '${(n / 1000).toStringAsFixed(n >= 10000 ? 0 : 1)}k';
  }
  return '$n';
}
