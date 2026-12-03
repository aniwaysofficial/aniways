import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:aniways/core/constants.dart';
import 'package:aniways/core/services/image_cache_service.dart';
import 'package:aniways/core/theme/category_colors.dart';
import 'package:aniways/core/widgets/aniways_snackbar.dart';
import 'package:aniways/core/widgets/one_ui_bottom_sheet.dart';

/// Opens the One UI bottom sheet with Ko-fi and UPI support options.
Future<void> showSupportSheet(BuildContext context) {
  HapticFeedback.selectionClick();
  return showOneUiBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    topRadius: 28,
    builder: (sheetContext) => _SupportSheet(parentContext: context),
  );
}

class _SupportSheet extends StatefulWidget {
  const _SupportSheet({required this.parentContext});

  final BuildContext parentContext;

  @override
  State<_SupportSheet> createState() => _SupportSheetState();
}

class _SupportSheetState extends State<_SupportSheet> {
  static const List<int?> _presetAmounts = [null, 50, 100, 200, 500];
  int? _selectedAmount;
  bool _copiedUpi = false;

  Future<void> _openKofi() async {
    HapticFeedback.lightImpact();
    final uri = Uri.parse(AppConstants.kofiUrl);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _copyUpiId() async {
    HapticFeedback.selectionClick();
    await Clipboard.setData(const ClipboardData(text: AppConstants.upiId));
    if (!mounted) return;
    setState(() => _copiedUpi = true);
    if (widget.parentContext.mounted) {
      AniwaysSnackBar.success(
        widget.parentContext,
        message: 'UPI ID copied: ${AppConstants.upiId}',
      );
    }
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiedUpi = false);
    });
  }

  Future<void> _launchUpi() async {
    HapticFeedback.lightImpact();
    final uri = Uri(
      scheme: 'upi',
      host: 'pay',
      queryParameters: {
        'pa': AppConstants.upiId,
        'pn': AppConstants.upiPayeeName,
        'tn': 'Aniways Support',
        'cu': 'INR',
        if (_selectedAmount != null) 'am': _selectedAmount.toString(),
      },
    );
    var launched = false;
    try {
      launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      launched = false;
    }

    if (!launched && mounted) {
      await Clipboard.setData(const ClipboardData(text: AppConstants.upiId));
      if (!mounted) return;
      Navigator.pop(context);
      if (widget.parentContext.mounted) {
        AniwaysSnackBar.info(
          widget.parentContext,
          message: 'No UPI app found — UPI ID copied (${AppConstants.upiId})',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final cat = CategoryColors.of(context);

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          MediaQuery.viewPaddingOf(context).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Header ───────────────────────────────────────────────
            Column(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: cs.primary.withValues(alpha: 0.24),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.favorite_rounded,
                    color: cs.onPrimaryContainer,
                    size: 26,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Support ${AppConstants.appName}',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${AppConstants.appName} is free and open source. Your support helps keep updates and new features coming!',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // ── 1. Ko-fi Card ────────────────────────────────────────
            Material(
              color: cs.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _openKofi,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFF5E5B)
                              .withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: CachedNetworkImage(
                          imageUrl: 'https://storage.ko-fi.com/cdn/brandasset/v2/kofi_symbol.png',
                          cacheManager: ImageCacheService.animeImageCache,
                          fit: BoxFit.contain,
                          errorWidget: (_, _, _) => const Icon(
                            Icons.local_cafe_rounded,
                            color: Color(0xFFFF5E5B),
                            size: 22,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Ko-fi',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'International · Cards, PayPal & more',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.open_in_new_rounded,
                        size: 18,
                        color: cs.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),

            // ── 2. UPI Card ──────────────────────────────────────────
            Container(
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
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: cat.downloads.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.currency_rupee_rounded,
                          color: cat.downloads,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'UPI (India)',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'GPay, PhonePe, Paytm, BHIM & more',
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

                  // Quick-amount single-row pill selector
                  Row(
                    children: [
                      for (var i = 0; i < _presetAmounts.length; i++) ...[
                        if (i > 0) const SizedBox(width: 6),
                        Expanded(
                          child: _AmountPill(
                            label: _presetAmounts[i] == null
                                ? 'Any'
                                : '₹${_presetAmounts[i]}',
                            selected: _selectedAmount == _presetAmounts[i],
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(
                                () => _selectedAmount = _presetAmounts[i],
                              );
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),

                  // UPI ID copy pill
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'UPI ID',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 1),
                              SelectableText(
                                AppConstants.upiId,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _copyUpiId,
                          icon: Icon(
                            _copiedUpi
                                ? Icons.check_rounded
                                : Icons.copy_rounded,
                            size: 16,
                          ),
                          label: Text(_copiedUpi ? 'Copied' : 'Copy'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  FilledButton.icon(
                    onPressed: _launchUpi,
                    icon: const Icon(
                      Icons.account_balance_wallet_rounded,
                      size: 18,
                    ),
                    label: Text(
                      _selectedAmount == null
                          ? 'Pay with UPI App'
                          : 'Pay ₹$_selectedAmount with UPI App',
                    ),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AmountPill extends StatelessWidget {
  const _AmountPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: selected ? cs.primaryContainer : cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? cs.onPrimaryContainer : cs.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
