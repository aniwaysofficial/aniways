import 'package:flutter/material.dart';

/// One UI standard bottom sheet drag handle pill.
class OneUiDragHandle extends StatelessWidget {
  const OneUiDragHandle({
    super.key,
    this.width = 38,
    this.height = 4,
    this.margin = const EdgeInsets.only(top: 12, bottom: 12),
    this.color,
  });

  final double width;
  final double height;
  final EdgeInsetsGeometry margin;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Container(
        width: width,
        height: height,
        margin: margin,
        decoration: BoxDecoration(
          color: color ?? cs.outlineVariant.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(height / 2),
        ),
      ),
    );
  }
}

/// Opens a modal bottom sheet pre-styled according to Aniways's One UI design language:
/// - Rounded top corners (24dp default)
/// - Surface background color
/// - Scoped to the active navigator so back press dismisses the sheet first
/// - Consistent scroll and dismissal behavior
Future<T?> showOneUiBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool useRootNavigator = true,
  bool isDismissible = true,
  bool enableDrag = true,
  bool? showDragHandle,
  Color? backgroundColor,
  double topRadius = 24.0,
  ThemeData? theme,
}) {
  final callerTheme = theme ?? Theme.of(context);
  final cs = callerTheme.colorScheme;
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    isScrollControlled: isScrollControlled,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    showDragHandle: showDragHandle,
    backgroundColor: backgroundColor ?? cs.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(topRadius)),
    ),
    builder: (ctx) => Theme(
      data: callerTheme,
      child: builder(ctx),
    ),
  );
}

/// Opens a One UI confirmation bottom sheet with a drag handle, title, message,
/// and side-by-side cancel/confirm buttons.
///
/// Returns `true` when confirmed, `false` when the secondary button is tapped,
/// or `null` when dismissed via scrim tap / back navigation.
Future<bool?> showOneUiConfirmSheet({
  required BuildContext context,
  required String title,
  required String message,
  String cancelLabel = 'Cancel',
  required String confirmLabel,
  IconData? confirmIcon,
  bool destructive = false,
}) {
  return showOneUiBottomSheet<bool>(
    context: context,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      final confirmStyle = FilledButton.styleFrom(
        backgroundColor: destructive ? cs.error : cs.primary,
        foregroundColor: destructive ? cs.onError : cs.onPrimary,
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      );
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const OneUiDragHandle(margin: EdgeInsets.only(bottom: 14)),
              Text(
                title,
                style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(cancelLabel),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: confirmIcon != null
                        ? FilledButton.icon(
                            style: confirmStyle,
                            onPressed: () => Navigator.of(ctx).pop(true),
                            icon: Icon(confirmIcon, size: 18),
                            label: Text(confirmLabel),
                          )
                        : FilledButton(
                            style: confirmStyle,
                            onPressed: () => Navigator.of(ctx).pop(true),
                            child: Text(confirmLabel),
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
}
