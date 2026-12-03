import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:aniways/core/database/app_database.dart';
import 'package:aniways/core/database/repositories/collection_repository.dart';
import 'package:aniways/core/widgets/one_ui_bottom_sheet.dart';

/// Icon options available for user-created custom collections.
const Map<String, IconData> kCustomCollectionIcons = {
  'folder': Icons.folder_special_rounded,
  'star': Icons.star_rounded,
  'favorite': Icons.favorite_rounded,
  'bookmark': Icons.bookmark_rounded,
  'bolt': Icons.bolt_rounded,
  'auto_awesome': Icons.auto_awesome_rounded,
  'local_fire_department': Icons.local_fire_department_rounded,
  'theaters': Icons.theaters_rounded,
  'live_tv': Icons.live_tv_rounded,
  'music_note': Icons.music_note_rounded,
  'headphones': Icons.headphones_rounded,
  'mood': Icons.mood_rounded,
  'sentiment_very_satisfied': Icons.sentiment_very_satisfied_rounded,
  'nightlight': Icons.nightlight_round,
  'wb_sunny': Icons.wb_sunny_rounded,
  'sports_esports': Icons.sports_esports_rounded,
  'sports_martial_arts': Icons.sports_martial_arts_rounded,
  'shield': Icons.shield_rounded,
  'rocket_launch': Icons.rocket_launch_rounded,
  'psychology': Icons.psychology_rounded,
  'visibility': Icons.visibility_rounded,
  'coffee': Icons.coffee_rounded,
  'eco': Icons.eco_rounded,
  'pets': Icons.pets_rounded,
  'diamond': Icons.diamond_rounded,
  'emoji_events': Icons.emoji_events_rounded,
  'schedule': Icons.schedule_rounded,
  'explore': Icons.explore_rounded,
};

/// Resolves a stored [iconName] to its [IconData].
IconData customCollectionIcon(String? iconName) =>
    kCustomCollectionIcons[iconName] ?? Icons.folder_special_rounded;

/// Opens a One UI bottom sheet to create a new custom collection or
/// rename/update an existing one. Returns the created/updated [Collection]
/// on save, or `null` if cancelled.
Future<Collection?> showCreateOrEditCollectionDialog(
  BuildContext context, {
  Collection? existing,
}) async {
  return showOneUiBottomSheet<Collection>(
    context: context,
    builder: (ctx) => _CreateOrEditCollectionSheet(existing: existing),
  );
}

class _CreateOrEditCollectionSheet extends StatefulWidget {
  const _CreateOrEditCollectionSheet({this.existing});

  final Collection? existing;

  @override
  State<_CreateOrEditCollectionSheet> createState() =>
      _CreateOrEditCollectionSheetState();
}

class _CreateOrEditCollectionSheetState
    extends State<_CreateOrEditCollectionSheet> {
  late final TextEditingController _nameController;
  late String _selectedIcon;
  bool _iconsExpanded = false;
  bool _saving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.existing?.name ?? '');
    _selectedIcon = widget.existing?.iconName ?? 'folder';
    if (!kCustomCollectionIcons.containsKey(_selectedIcon)) {
      _selectedIcon = 'folder';
    }
    final selectedIndex = kCustomCollectionIcons.keys.toList().indexOf(
      _selectedIcon,
    );
    if (selectedIndex >= 12) {
      _iconsExpanded = true;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _errorText = 'Please enter a collection name');
      return;
    }

    setState(() {
      _saving = true;
      _errorText = null;
    });

    try {
      final repo = CollectionRepository.instance;
      if (widget.existing != null) {
        final existing = widget.existing!;
        if (existing.isSystem) {
          await repo.renameSystemCollection(existing.id, name: name);
          if (!mounted) return;
          Navigator.of(context).pop(existing.copyWith(name: name));
        } else {
          await repo.updateCustomCollection(
            existing.id,
            name: name,
            iconName: _selectedIcon,
          );
          if (!mounted) return;
          Navigator.of(context).pop(
            existing.copyWith(
              name: name,
              iconName: Value(_selectedIcon),
            ),
          );
        }
      } else {
        final created = await repo.createCustomCollection(
          name: name,
          iconName: _selectedIcon,
        );
        if (!mounted) return;
        Navigator.of(context).pop(created);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorText = 'Failed to save collection';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final existing = widget.existing;
    final isEditing = existing != null;
    final isSystem = existing?.isSystem ?? false;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const OneUiDragHandle(margin: EdgeInsets.only(bottom: 14)),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isSystem
                          ? 'Rename List'
                          : (isEditing ? 'Edit Collection' : 'New Collection'),
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                    tooltip: 'Close',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameController,
                autofocus: true,
                maxLength: 40,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: isSystem ? 'List name' : 'Collection name',
                  hintText: 'e.g. Weekend Binge, Top Action',
                  errorText: _errorText,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onSubmitted: (_) => _submit(),
              ),
              if (!isSystem) ...[
                const SizedBox(height: 12),
                Text(
                  'ICON',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                  ),
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) {
                    const spacing = 8.0;
                    final columns =
                        ((constraints.maxWidth + spacing) / (44.0 + spacing))
                            .floor()
                            .clamp(5, 8);
                    final entries = kCustomCollectionIcons.entries.toList();
                    final collapsedCount = (columns * 2).clamp(
                      1,
                      entries.length,
                    );
                    final visibleEntries = _iconsExpanded
                        ? entries
                        : entries.take(collapsedCount).toList();
                    final hasMore = entries.length > collapsedCount;

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AnimatedSize(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.topCenter,
                          child: GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: columns,
                                  crossAxisSpacing: spacing,
                                  mainAxisSpacing: spacing,
                                  childAspectRatio: 1,
                                ),
                            itemCount: visibleEntries.length,
                            itemBuilder: (context, index) {
                              final entry = visibleEntries[index];
                              final selected = _selectedIcon == entry.key;
                              return InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() => _selectedIcon = entry.key);
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? cs.primaryContainer
                                        : cs.surfaceContainerHighest.withValues(
                                            alpha: 0.6,
                                          ),
                                    borderRadius: BorderRadius.circular(12),
                                    border: selected
                                        ? Border.all(
                                            color: cs.primary,
                                            width: 1.5,
                                          )
                                        : null,
                                  ),
                                  child: Icon(
                                    entry.value,
                                    size: 20,
                                    color: selected
                                        ? cs.onPrimaryContainer
                                        : cs.onSurfaceVariant,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        if (hasMore) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.center,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(
                                  () => _iconsExpanded = !_iconsExpanded,
                                );
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _iconsExpanded
                                          ? 'Show less'
                                          : 'More icons (${entries.length - collapsedCount})',
                                      style: TextStyle(
                                        color: cs.primary,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    Icon(
                                      _iconsExpanded
                                          ? Icons.keyboard_arrow_up_rounded
                                          : Icons.keyboard_arrow_down_rounded,
                                      size: 17,
                                      color: cs.primary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed:
                          _saving ? null : () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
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
                      onPressed: _saving ? null : _submit,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(isEditing ? 'Save' : 'Create'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
