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
  'bolt': Icons.bolt_rounded,
  'auto_awesome': Icons.auto_awesome_rounded,
  'theaters': Icons.theaters_rounded,
  'music_note': Icons.music_note_rounded,
  'local_fire_department': Icons.local_fire_department_rounded,
  'mood': Icons.mood_rounded,
  'nightlight': Icons.nightlight_round,
  'sports_esports': Icons.sports_esports_rounded,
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
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: kCustomCollectionIcons.entries.map((entry) {
                    final selected = _selectedIcon == entry.key;
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _selectedIcon = entry.key);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: selected
                              ? cs.primaryContainer
                              : cs.surfaceContainerHighest
                                  .withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(12),
                          border: selected
                              ? Border.all(color: cs.primary, width: 1.5)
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
                  }).toList(),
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
