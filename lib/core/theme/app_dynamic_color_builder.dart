import 'package:dynamic_color/dynamic_color.dart' as dc;
import 'package:flutter/material.dart';
// ignore: depend_on_referenced_packages
import 'package:material_ui/material_ui.dart' as mui;

/// Bridges `dynamic_color` v2's `material_ui.ColorScheme` to Flutter's
/// `package:flutter/material.dart` [ColorScheme].
class AppDynamicColorBuilder extends StatelessWidget {
  const AppDynamicColorBuilder({super.key, required this.builder});

  final Widget Function(ColorScheme? lightDynamic, ColorScheme? darkDynamic)
      builder;

  static ColorScheme? _toMaterialScheme(
    mui.ColorScheme? src,
    Brightness brightness,
  ) {
    if (src == null) return null;
    return ColorScheme(
      brightness: brightness,
      primary: src.primary,
      onPrimary: src.onPrimary,
      primaryContainer: src.primaryContainer,
      onPrimaryContainer: src.onPrimaryContainer,
      secondary: src.secondary,
      onSecondary: src.onSecondary,
      secondaryContainer: src.secondaryContainer,
      onSecondaryContainer: src.onSecondaryContainer,
      tertiary: src.tertiary,
      onTertiary: src.onTertiary,
      tertiaryContainer: src.tertiaryContainer,
      onTertiaryContainer: src.onTertiaryContainer,
      error: src.error,
      onError: src.onError,
      errorContainer: src.errorContainer,
      onErrorContainer: src.onErrorContainer,
      surface: src.surface,
      onSurface: src.onSurface,
      surfaceContainerHighest: src.surfaceContainerHighest,
      onSurfaceVariant: src.onSurfaceVariant,
      outline: src.outline,
      outlineVariant: src.outlineVariant,
      shadow: src.shadow,
      scrim: src.scrim,
      inverseSurface: src.inverseSurface,
      onInverseSurface: src.onInverseSurface,
      inversePrimary: src.inversePrimary,
      surfaceTint: src.surfaceTint,
    );
  }

  @override
  Widget build(BuildContext context) {
    return dc.DynamicColorBuilder(
      builder: (light, dark) => builder(
        _toMaterialScheme(light, Brightness.light),
        _toMaterialScheme(dark, Brightness.dark),
      ),
    );
  }
}
