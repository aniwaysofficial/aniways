import 'package:flutter/material.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

/// Material 3 Expressive morphing-shape loading indicator backed by
/// `material_3_expressive`'s [M3ELoadingIndicator].
///
/// Use [contained] for the filled circular container variant on full-screen or
/// overlay loaders.
class AniwaysLoadingIndicator extends StatelessWidget {
  const AniwaysLoadingIndicator({
    super.key,
    this.size = 48,
    this.color,
    this.contained = false,
    this.containerColor,
  });

  final double size;
  final Color? color;
  final bool contained;
  final Color? containerColor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return M3ELoadingIndicator(
      variant: contained
          ? M3ELoadingIndicatorVariant.contained
          : M3ELoadingIndicatorVariant.defaultStyle,
      size: size,
      color: color ?? (contained ? cs.onPrimaryContainer : cs.primary),
      containerColor: containerColor ?? cs.primaryContainer,
    );
  }
}
