import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:aniways/core/network/extractor_service.dart';
import 'package:aniways/core/services/download_manager.dart';
import 'package:aniways/core/storage/shared_preferences_service.dart';
import 'package:aniways/core/widgets/aniways_loading_indicator.dart';
import 'package:aniways/core/widgets/one_ui_bottom_sheet.dart';
import 'package:aniways/models/anime_media.dart';
import 'package:aniways/providers/watch_provider.dart';
import 'package:aniways/screens/settings/settings_components.dart';

typedef StreamAudioPickResult = ({bool proceed, List<String>? selectedTracks});

/// Checks if [episode] has multiple demuxed HLS audio tracks.
///
/// If 0 or 1 tracks exist, immediately returns `(proceed: true, selectedTracks: null)`.
/// If multiple tracks exist, prompts the user with a One UI multi-select sheet
/// to pick 1 or more tracks before queueing the download.
Future<StreamAudioPickResult> pickStreamAudioTracksForDownload(
  BuildContext context, {
  required AnimeMedia anime,
  required EpisodeItem episode,
  required String audio,
  String? preferredProviderId,
  WatchProvider? watchProvider,
}) async {
  final prefs = SharedPreferencesService();
  final savedDownloadAudios = prefs.getPreferredDownloadStreamAudios(anime.id);
  if (savedDownloadAudios != null && savedDownloadAudios.isNotEmpty) {
    return (proceed: true, selectedTracks: savedDownloadAudios);
  }

  // If the user has a global Preferred Dub Language configured in Settings and
  // is downloading DUB, DownloadManager automatically filters to that language.
  if (audio == 'dub' && prefs.preferredDubLanguage != 'default') {
    return (proceed: true, selectedTracks: null);
  }

  List<({String name, String? language, bool isDefault})>? knownTracks;

  // Fast path: reuse already-loaded player tracks when downloading the active episode.
  if (watchProvider != null &&
      watchProvider.currentEpisode?.number == episode.number &&
      watchProvider.selectedAudio.name == audio &&
      watchProvider.hasMultiEmbeddedAudio) {
    final activeLabel = watchProvider.currentEmbeddedAudioLabel.toLowerCase();
    knownTracks = watchProvider.availableEmbeddedAudioTracks.map((t) {
      final name = (t.label?.trim().isNotEmpty == true)
          ? t.label!.trim()
          : (t.language?.trim().isNotEmpty == true
                ? t.language!.trim().toUpperCase()
                : 'Audio');
      final lang = t.language?.trim();
      final isDefault =
          name.toLowerCase() == activeLabel ||
          lang?.toLowerCase() == activeLabel;
      return (name: name, language: lang, isDefault: isDefault);
    }).toList();
  } else {
    knownTracks = DownloadManager.instance.getCachedStreamAudioTracks(
      animeId: anime.id,
      preferredProviderId: preferredProviderId,
      audio: audio,
    );
  }

  if (knownTracks != null && knownTracks.length <= 1) {
    return (proceed: true, selectedTracks: null);
  }

  if (!context.mounted) {
    return (proceed: true, selectedTracks: null);
  }

  final Future<List<({String name, String? language, bool isDefault})>>?
  probeFuture = knownTracks == null
      ? DownloadManager.instance.probeStreamAudioTracks(
          anime: anime,
          episodeNumber: episode.number,
          audio: audio,
          preferredProviderId: preferredProviderId,
          episodeIdHint: episode.id,
        )
      : null;

  final preferredLanguage = audio == 'sub'
      ? SharedPreferencesService.originalLanguageForCountry(
          anime.countryOfOrigin,
        )
      : null;

  final chosen =
      await showOneUiBottomSheet<
        ({List<String> tracks, bool remember, bool autoProceed})
      >(
        context: context,
        useRootNavigator: false,
        showDragHandle: true,
        topRadius: 28,
        builder: (sheetCtx) => _StreamAudioPickerSheet(
          initialTracks: knownTracks,
          probeFuture: probeFuture,
          preferredLanguage: preferredLanguage,
        ),
      );

  if (chosen == null) {
    return (proceed: false, selectedTracks: null);
  }
  if (chosen.autoProceed) {
    return (proceed: true, selectedTracks: null);
  }
  if (chosen.tracks.isEmpty) {
    return (proceed: false, selectedTracks: null);
  }
  if (chosen.remember) {
    await prefs.setPreferredDownloadStreamAudios(anime.id, chosen.tracks);
  }
  return (proceed: true, selectedTracks: chosen.tracks);
}

class _StreamAudioPickerSheet extends StatefulWidget {
  const _StreamAudioPickerSheet({
    this.initialTracks,
    this.probeFuture,
    this.preferredLanguage,
  });

  final List<({String name, String? language, bool isDefault})>? initialTracks;
  final Future<List<({String name, String? language, bool isDefault})>>?
  probeFuture;
  final String? preferredLanguage;

  @override
  State<_StreamAudioPickerSheet> createState() =>
      _StreamAudioPickerSheetState();
}

class _StreamAudioPickerSheetState extends State<_StreamAudioPickerSheet> {
  List<({String name, String? language, bool isDefault})> _tracks = const [];
  final Set<String> _selected = {};
  final Set<String> _defaultSelection = {};
  bool _isLoading = true;
  bool _rememberForAnime = true;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialTracks;
    if (initial != null) {
      _applyTracks(initial);
    } else {
      _runProbe();
    }
  }

  Future<void> _runProbe() async {
    final future = widget.probeFuture;
    if (future == null) return;
    final probed = await future;
    if (!mounted) return;
    if (probed.length <= 1) {
      Navigator.of(context).pop((
        tracks: const <String>[],
        remember: false,
        autoProceed: true,
      ));
      return;
    }
    setState(() {
      _applyTracks(probed);
    });
  }

  void _applyTracks(
    List<({String name, String? language, bool isDefault})> tracks,
  ) {
    _tracks = tracks;
    _selected.clear();
    _defaultSelection.clear();
    final prefLang = widget.preferredLanguage;
    if (prefLang != null && prefLang.isNotEmpty) {
      for (final t in tracks) {
        if (SharedPreferencesService.matchesAudioTrack(
          prefLang,
          label: t.name,
          language: t.language,
        )) {
          _defaultSelection.add(t.name);
          break;
        }
      }
    }
    if (_defaultSelection.isEmpty) {
      for (final t in tracks) {
        if (t.isDefault) {
          _defaultSelection.add(t.name);
          break;
        }
      }
    }
    if (_defaultSelection.isEmpty && tracks.isNotEmpty) {
      _defaultSelection.add(tracks.first.name);
    }
    _selected.addAll(_defaultSelection);
    _isLoading = false;
  }

  bool get _allSelected =>
      _tracks.isNotEmpty && _selected.length == _tracks.length;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    if (_isLoading) {
      return SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            8,
            20,
            MediaQuery.viewPaddingOf(context).bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const AniwaysLoadingIndicator(contained: true, size: 40),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Preparing Download',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Getting episode ready…',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          MediaQuery.viewPaddingOf(context).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.audiotrack_rounded,
                    color: cs.onPrimaryContainer,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Select Audio Tracks',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Choose 1 or more stream audio tracks to download',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      if (_allSelected) {
                        _selected
                          ..clear()
                          ..addAll(_defaultSelection);
                      } else {
                        _selected.addAll(_tracks.map((t) => t.name));
                      }
                    });
                  },
                  child: Text(_allSelected ? 'Default' : 'All'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < _tracks.length; i++) ...[
              if (i > 0) const SizedBox(height: 2),
              _AudioTrackTile(
                name: _tracks[i].name,
                language: _tracks[i].language,
                checked: _selected.contains(_tracks[i].name),
                isFirst: i == 0,
                isLast: i == _tracks.length - 1,
                onChanged: (val) {
                  HapticFeedback.selectionClick();
                  setState(() {
                    if (val == true) {
                      _selected.add(_tracks[i].name);
                    } else {
                      _selected.remove(_tracks[i].name);
                    }
                  });
                },
              ),
            ],
            const SizedBox(height: 12),
            Material(
              color: cs.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: SwitchListTile(
                value: _rememberForAnime,
                onChanged: (val) {
                  HapticFeedback.selectionClick();
                  setState(() => _rememberForAnime = val);
                },
                title: const Text(
                  'Remember for this anime',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                ),
                subtitle: Text(
                  'Skip asking for future episodes of this anime',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _selected.isEmpty
                  ? null
                  : () {
                      HapticFeedback.lightImpact();
                      Navigator.of(context).pop((
                        tracks: _selected.toList(),
                        remember: _rememberForAnime,
                        autoProceed: false,
                      ));
                    },
              icon: const Icon(Icons.download_rounded, size: 18),
              label: Text(
                _selected.length == 1
                    ? 'Download (${_selected.first})'
                    : 'Download (${_selected.length} audio tracks)',
              ),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AudioTrackTile extends StatelessWidget {
  const _AudioTrackTile({
    required this.name,
    required this.language,
    required this.checked,
    required this.isFirst,
    required this.isLast,
    required this.onChanged,
  });

  final String name;
  final String? language;
  final bool checked;
  final bool isFirst;
  final bool isLast;
  final ValueChanged<bool?> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final langLabel = language?.trim();
    final showLang =
        langLabel != null &&
        langLabel.isNotEmpty &&
        langLabel.toLowerCase() != name.toLowerCase();

    return Material(
      color: cs.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: settingsTileBorderRadius(
          isFirst: isFirst,
          isLast: isLast,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: CheckboxListTile(
        value: checked,
        onChanged: onChanged,
        activeColor: cs.primary,
        controlAffinity: ListTileControlAffinity.trailing,
        title: Text(
          name,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
        ),
        subtitle: showLang
            ? Text(
                langLabel.toUpperCase(),
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              )
            : null,
      ),
    );
  }
}
