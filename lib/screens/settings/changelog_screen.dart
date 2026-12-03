import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:aniways/core/constants.dart';
import 'package:aniways/core/services/app_info_service.dart';
import 'package:aniways/core/update/update_models.dart';
import 'package:aniways/core/update/update_service.dart';
import 'package:aniways/core/widgets/anime_states.dart';
import 'package:aniways/core/widgets/aniways_loading_indicator.dart';
import 'package:aniways/core/widgets/aniways_refresh_indicator.dart';
import 'package:aniways/core/widgets/aniways_snackbar.dart';
import 'package:aniways/core/widgets/one_ui_scroll_view.dart';
import 'package:aniways/core/widgets/update_bottom_sheet.dart';
import 'package:aniways/screens/settings/settings_components.dart';

/// Displays past and current GitHub release notes inside the app.
class ChangelogScreen extends StatefulWidget {
  const ChangelogScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<ChangelogScreen> createState() => _ChangelogScreenState();
}

class _ChangelogScreenState extends State<ChangelogScreen> {
  List<AppRelease>? _releases;
  String? _error;
  bool _loading = true;
  bool _checkingUpdate = false;
  String? _updateStatus;
  final Set<String> _expandedVersions = {};

  @override
  void initState() {
    super.initState();
    _releases = UpdateService.instance.cachedReleases;
    if (_releases != null) {
      _loading = false;
      _seedExpanded(_releases!);
    } else {
      _load();
    }
  }

  void _seedExpanded(List<AppRelease> releases) {
    final currentVersion = AppInfoService.instance.version;
    for (final release in releases) {
      if (release.version == currentVersion) {
        _expandedVersions.add(release.version);
      }
    }
  }

  Future<void> _load({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await UpdateService.instance.fetchReleases(
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      _seedExpanded(list);
      setState(() {
        _releases = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load release notes. Check your connection.';
        _loading = false;
      });
    }
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _checkForUpdates() async {
    if (_checkingUpdate) return;
    HapticFeedback.lightImpact();
    setState(() {
      _checkingUpdate = true;
      _updateStatus = null;
    });

    final res = await UpdateService.instance.checkForUpdate(isManual: true);
    if (!mounted) return;

    setState(() {
      _checkingUpdate = false;
      if (res.hasUpdate && res.release != null) {
        _updateStatus = 'v${res.release!.version} is ready to install.';
      } else if (res.errorMessage != null) {
        _updateStatus = res.errorMessage;
      } else {
        _updateStatus =
            'You are on the latest version (v${AppInfoService.instance.version}).';
      }
    });

    if (res.hasUpdate && res.release != null) {
      _load(forceRefresh: true);
      UpdateBottomSheet.show(context, res.release!);
    } else if (res.errorMessage != null) {
      AniwaysSnackBar.error(context, message: res.errorMessage!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final currentVersion = AppInfoService.instance.version;

    return Scaffold(
      body: AniwaysRefreshIndicator(
        onRefresh: () => _load(forceRefresh: true),
        child: OneUiScrollView(
          title: 'Updates',
          showBackButton: !widget.embedded,
          bottomPadding: MediaQuery.viewPaddingOf(context).bottom + 24,
          actions: [
            IconButton(
              tooltip: 'Open Releases on GitHub',
              onPressed: () => _openUrl(AppConstants.releasesUrl),
              icon: const Icon(Icons.open_in_new_rounded),
            ),
          ],
          children: [
            Padding(
              padding: kSettingsHorizontalPadding,
              child: ValueListenableBuilder<AppRelease?>(
                valueListenable: UpdateService.instance.availableUpdateNotifier,
                builder: (context, availableUpdate, _) {
                  return _UpdateStatusCard(
                    currentVersion: currentVersion,
                    availableUpdate: availableUpdate,
                    isChecking: _checkingUpdate,
                    statusMessage: _updateStatus,
                    onCheckForUpdates: _checkForUpdates,
                    onInstallUpdate: availableUpdate != null
                        ? () {
                            HapticFeedback.lightImpact();
                            UpdateBottomSheet.show(context, availableUpdate);
                          }
                        : null,
                  );
                },
              ),
            ),
            const SizedBox(height: 20),
            if (_loading && (_releases == null || _releases!.isEmpty))
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 80),
                child: Center(child: AniwaysLoadingIndicator(contained: true)),
              )
            else if (_error != null && (_releases == null || _releases!.isEmpty))
              Padding(
                padding: kSettingsHorizontalPadding,
                child: ErrorCard(
                  message: _error!,
                  onRetry: () => _load(forceRefresh: true),
                ),
              )
            else if (_releases == null || _releases!.isEmpty)
              Padding(
                padding: kSettingsHorizontalPadding,
                child: Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        Icons.new_releases_outlined,
                        size: 36,
                        color: cs.onSurfaceVariant,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'No releases published yet',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else ...[
              const SettingsSectionHeader('Release History'),
              Padding(
                padding: kSettingsHorizontalPadding,
                child: Column(
                  children: [
                    for (var i = 0; i < _releases!.length; i++) ...[
                      if (i > 0) const SizedBox(height: 10),
                      _ReleaseCard(
                        release: _releases![i],
                        isLatest: i == 0,
                        isCurrent: _releases![i].version == currentVersion,
                        expanded: _expandedVersions.contains(
                          _releases![i].version,
                        ),
                        onToggle: () {
                          setState(() {
                            final v = _releases![i].version;
                            if (!_expandedVersions.remove(v)) {
                              _expandedVersions.add(v);
                            }
                          });
                        },
                        onOpenRelease: _releases![i].htmlUrl.isNotEmpty
                            ? () => _openUrl(_releases![i].htmlUrl)
                            : null,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReleaseCard extends StatelessWidget {
  const _ReleaseCard({
    required this.release,
    required this.isLatest,
    required this.isCurrent,
    required this.expanded,
    required this.onToggle,
    this.onOpenRelease,
  });

  final AppRelease release;
  final bool isLatest;
  final bool isCurrent;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback? onOpenRelease;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final notes = release.changelog.trim().isEmpty
        ? 'No release notes provided.'
        : release.changelog.trim();

    return Material(
      color: cs.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'v${release.version}',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (isCurrent)
                              _Badge(
                                label: 'Installed',
                                bg: cs.primaryContainer,
                                fg: cs.onPrimaryContainer,
                              ),
                            if (isLatest && !isCurrent)
                              _Badge(
                                label: 'Latest',
                                bg: cs.tertiaryContainer,
                                fg: cs.onTertiaryContainer,
                              ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          release.title.isNotEmpty &&
                                  release.title != release.tagName
                              ? '${release.title} · ${release.relativeDate}'
                              : 'Released ${release.relativeDate}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: cs.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            Divider(
              height: 1,
              color: cs.outlineVariant.withValues(alpha: 0.25),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MarkdownBody(
                    data: notes,
                    selectable: false,
                    onTapLink: (_, href, _) {
                      if (href != null) {
                        final uri = Uri.tryParse(href);
                        if (uri != null) {
                          launchUrl(uri, mode: LaunchMode.externalApplication);
                        }
                      }
                    },
                    styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
                      p: theme.textTheme.bodyMedium?.copyWith(
                        color: cs.onSurface,
                        height: 1.45,
                        fontSize: 13,
                      ),
                      h1: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: cs.primary,
                      ),
                      h2: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: cs.primary,
                      ),
                      h3: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                      listBullet: TextStyle(
                        color: cs.primary,
                        fontWeight: FontWeight.bold,
                      ),
                      code: TextStyle(
                        backgroundColor: cs.surfaceContainerHighest,
                        color: cs.onSurface,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  if (onOpenRelease != null) ...[
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: onOpenRelease,
                        icon: const Icon(Icons.open_in_new_rounded, size: 16),
                        label: const Text('View on GitHub'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _UpdateStatusCard extends StatelessWidget {
  const _UpdateStatusCard({
    required this.currentVersion,
    required this.availableUpdate,
    required this.isChecking,
    required this.statusMessage,
    required this.onCheckForUpdates,
    this.onInstallUpdate,
  });

  final String currentVersion;
  final AppRelease? availableUpdate;
  final bool isChecking;
  final String? statusMessage;
  final VoidCallback onCheckForUpdates;
  final VoidCallback? onInstallUpdate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final hasUpdate = availableUpdate != null;

    final subtitle = statusMessage ??
        (hasUpdate
            ? 'v${availableUpdate!.version} available · ${availableUpdate!.relativeDate}'
            : 'Installed: v$currentVersion');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: (hasUpdate ? cs.primary : cs.secondary)
                      .withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  hasUpdate
                      ? Icons.system_update_rounded
                      : Icons.verified_rounded,
                  color: hasUpdate ? cs.primary : cs.secondary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasUpdate
                          ? 'Update Available'
                          : '${AppConstants.appName} Updates',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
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
          if (hasUpdate && onInstallUpdate != null)
            FilledButton.icon(
              onPressed: onInstallUpdate,
              icon: const Icon(Icons.download_rounded, size: 18),
              label: Text('Update to v${availableUpdate!.version}'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            )
          else
            FilledButton.tonalIcon(
              onPressed: isChecking ? null : onCheckForUpdates,
              icon: isChecking
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        strokeCap: StrokeCap.round,
                        color: cs.primary,
                      ),
                    )
                  : const Icon(Icons.sync_rounded, size: 18),
              label: Text(isChecking ? 'Checking...' : 'Check for updates'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.bg, required this.fg});

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}
