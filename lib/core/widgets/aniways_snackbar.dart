import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:aniways/navigation/main_navigation.dart'
    show MainNavigation, NavBarScope, kNavBarBottomMargin, kNavBarHeight;

/// Visual variant for [AniwaysSnackBar].
enum AniwaysSnackBarVariant {
  info,
  success,
  error,
}

/// Payload rendered inside the unified bottom Dynamic Island pill overlay.
class AniwaysToastData {
  const AniwaysToastData({
    required this.id,
    required this.message,
    required this.variant,
    this.icon,
    this.actionLabel,
    this.onAction,
    this.customAccent,
    this.extraBottomMargin = 0.0,
  });

  final int id;
  final String message;
  final AniwaysSnackBarVariant variant;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Color? customAccent;
  final double extraBottomMargin;
}

/// A One UI styled floating snackbar designed for Aniways.
///
/// Features:
/// - Matches the active dynamic or preset theme colors with rounded pill styling.
/// - Automatically integrates with Flutter Scaffold's floating snackbar layout,
///   positioning cleanly above the nav bar pill or above the system gesture inset.
/// - Dynamically shifts upward in real-time when returning from child routes to
///   screens where the floating nav bar pill becomes visible.
/// - Constrains max width on wide tablet and desktop displays so it appears as a centered toast.
/// - Built-in haptic feedback and icon badges.
class AniwaysSnackBar {
  AniwaysSnackBar._();

  /// Active transient action toast rendered in the unified bottom pill row.
  static final ValueNotifier<AniwaysToastData?> activeToastNotifier =
      ValueNotifier<AniwaysToastData?>(null);
  static Timer? _toastTimer;
  static int _nextToastId = 0;

  /// Dismisses the currently displayed action toast immediately.
  static void dismissCurrent() {
    _toastTimer?.cancel();
    _toastTimer = null;
    activeToastNotifier.value = null;
  }

  static void _publishToast({
    required String message,
    required AniwaysSnackBarVariant variant,
    IconData? icon,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
    double extraBottomMargin = 0.0,
    Color? customAccent,
  }) {
    final effectiveDuration = duration ??
        (actionLabel != null
            ? const Duration(seconds: 4)
            : const Duration(milliseconds: 2600));

    _toastTimer?.cancel();
    final id = ++_nextToastId;
    activeToastNotifier.value = AniwaysToastData(
      id: id,
      message: message,
      variant: variant,
      icon: icon,
      actionLabel: actionLabel,
      onAction: onAction,
      customAccent: customAccent,
      extraBottomMargin: extraBottomMargin,
    );
    _toastTimer = Timer(effectiveDuration, () {
      if (activeToastNotifier.value?.id == id) {
        activeToastNotifier.value = null;
      }
    });
  }

  /// Calculates the floating bottom margin.
  ///
  /// The base margin sits 12px above the system gesture inset. Nav bar clearance
  /// is dynamically animated via [MainNavigation.navPillVisible] inside [create].
  /// If [hasBottomNavBar] is explicitly true, the full clearance is included.
  static double calculateBottomMargin(
    BuildContext context, {
    bool? hasBottomNavBar,
    double extraBottomMargin = 0.0,
  }) {
    final effectiveHasNavBar =
        hasBottomNavBar ?? NavBarScope.hasNavBar(context);
    if (effectiveHasNavBar) {
      return kNavBarHeight + kNavBarBottomMargin + 12.0 + extraBottomMargin;
    }
    return 12.0 + extraBottomMargin;
  }

  /// Calculates margins (left, right, bottom) taking wide displays into account.
  static EdgeInsets calculateMargin(
    BuildContext context, {
    bool? hasBottomNavBar,
    double extraBottomMargin = 0.0,
  }) {
    final bottom = calculateBottomMargin(
      context,
      hasBottomNavBar: hasBottomNavBar,
      extraBottomMargin: extraBottomMargin,
    );
    final screenWidth = MediaQuery.sizeOf(context).width;

    // Centered pill on tablets/desktop
    if (screenWidth > 600) {
      final hMargin = (screenWidth - 460) / 2;
      return EdgeInsets.fromLTRB(hMargin, 0, hMargin, bottom);
    }

    return EdgeInsets.fromLTRB(16, 0, 16, bottom);
  }

  /// Creates a styled [SnackBar] ready to be passed to [ScaffoldMessenger].
  static SnackBar create(
    BuildContext context, {
    required String message,
    AniwaysSnackBarVariant variant = AniwaysSnackBarVariant.info,
    IconData? icon,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
    bool? hasBottomNavBar,
    double extraBottomMargin = 0.0,
    Color? customAccent,
  }) {
    final effectiveIcon = icon ??
        switch (variant) {
          AniwaysSnackBarVariant.error => Icons.error_outline_rounded,
          AniwaysSnackBarVariant.success => Icons.check_circle_rounded,
          AniwaysSnackBarVariant.info => null,
        };

    final effectiveDuration = duration ??
        (actionLabel != null
            ? const Duration(seconds: 4)
            : const Duration(milliseconds: 2600));

    final inheritedHasNavBar = NavBarScope.hasNavBar(context);

    return SnackBar(
      behavior: SnackBarBehavior.floating,
      dismissDirection: DismissDirection.none,
      backgroundColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        side: BorderSide.none,
      ),
      clipBehavior: Clip.none,
      margin: calculateMargin(
        context,
        hasBottomNavBar: false,
        extraBottomMargin: extraBottomMargin,
      ),
      padding: EdgeInsets.zero,
      duration: effectiveDuration,
      content: ListenableBuilder(
        listenable: Listenable.merge([
          MainNavigation.navPillVisible,
          MainNavigation.detailsPillDepth,
        ]),
        builder: (ctx, _) {
          final pillVisible = MainNavigation.navPillVisible.value;
          final inDetails = MainNavigation.detailsPillDepth.value > 0;
          final isKeyboardOpen = MediaQuery.viewInsetsOf(ctx).bottom > 0;
          final effectivePillVisible =
              (hasBottomNavBar ??
                  (inheritedHasNavBar || pillVisible || inDetails)) &&
              !isKeyboardOpen;

          // Resolve colors from the active overlay context (`ctx`) so when
          // navigating back from a cover-themed screen, the snackbar updates
          // immediately to the global app theme.
          final liveTheme = Theme.of(ctx);
          final liveCs = liveTheme.colorScheme;
          final liveDark = liveTheme.brightness == Brightness.dark;
          final liveAccent = (inDetails && customAccent != null)
              ? customAccent
              : switch (variant) {
                  AniwaysSnackBarVariant.error => liveCs.error,
                  AniwaysSnackBarVariant.success => liveCs.primary,
                  AniwaysSnackBarVariant.info => liveCs.primary,
                };
          final isPureBlack = liveDark &&
              (liveCs.surface == const Color(0xFF000000) ||
                  liveTheme.scaffoldBackgroundColor == const Color(0xFF000000));
          final bg = isPureBlack
              ? Color.alphaBlend(
                  liveAccent.withValues(
                    alpha: variant == AniwaysSnackBarVariant.error ? 0.16 : 0.10,
                  ),
                  const Color(0xFF202024),
                )
              : Color.alphaBlend(
                  liveAccent.withValues(
                    alpha: liveDark
                        ? (variant == AniwaysSnackBarVariant.error ? 0.24 : 0.22)
                        : (variant == AniwaysSnackBarVariant.error ? 0.16 : 0.14),
                  ),
                  liveDark ? const Color(0xFF1E1E22) : const Color(0xFFE4E4E8),
                );
          final borderColor = Color.alphaBlend(
            liveAccent.withValues(alpha: liveDark ? 0.32 : 0.24),
            liveCs.outlineVariant,
          ).withValues(alpha: liveDark ? 0.35 : 0.45);

          return AnimatedPadding(
            duration: const Duration(milliseconds: 240),
            curve: Curves.fastOutSlowIn,
            padding: EdgeInsets.only(
              bottom: effectivePillVisible
                  ? (kNavBarHeight + kNavBarBottomMargin)
                  : 0.0,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Container(
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: borderColor, width: 0.9),
                    boxShadow: [
                      BoxShadow(
                        color: liveAccent.withValues(
                          alpha: liveDark ? 0.18 : 0.10,
                        ),
                        blurRadius: 18,
                        spreadRadius: 1,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (effectiveIcon != null) ...[
                        Icon(
                          effectiveIcon,
                          size: 16,
                          color: liveAccent,
                        ),
                        const SizedBox(width: 8),
                      ],
                      Flexible(
                        child: Text(
                          message,
                          style: TextStyle(
                            color: liveCs.onSurface,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (actionLabel != null && onAction != null) ...[
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: () {
                            ScaffoldMessenger.of(ctx).hideCurrentSnackBar();
                            onAction();
                          },
                          style: TextButton.styleFrom(
                            foregroundColor: liveAccent,
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            textStyle: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                          child: Text(actionLabel),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Displays an informational or standard message.
  static void show(
    BuildContext context, {
    required String message,
    IconData? icon,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
    bool? hasBottomNavBar,
    double extraBottomMargin = 0.0,
    Color? customAccent,
  }) {
    HapticFeedback.lightImpact();
    _publishToast(
      message: message,
      variant: AniwaysSnackBarVariant.info,
      icon: icon,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
      extraBottomMargin: extraBottomMargin,
      customAccent: customAccent,
    );
  }

  /// Displays a success message.
  static void success(
    BuildContext context, {
    required String message,
    IconData? icon,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
    bool? hasBottomNavBar,
    double extraBottomMargin = 0.0,
    Color? customAccent,
  }) {
    HapticFeedback.lightImpact();
    _publishToast(
      message: message,
      variant: AniwaysSnackBarVariant.success,
      icon: icon ?? Icons.check_circle_rounded,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
      extraBottomMargin: extraBottomMargin,
      customAccent: customAccent,
    );
  }

  /// Displays an error or warning message.
  static void error(
    BuildContext context, {
    required String message,
    IconData? icon,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
    bool? hasBottomNavBar,
    double extraBottomMargin = 0.0,
    Color? customAccent,
  }) {
    HapticFeedback.mediumImpact();
    _publishToast(
      message: message,
      variant: AniwaysSnackBarVariant.error,
      icon: icon ?? Icons.error_outline_rounded,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
      extraBottomMargin: extraBottomMargin,
      customAccent: customAccent,
    );
  }

  /// Displays an info message.
  static void info(
    BuildContext context, {
    required String message,
    IconData? icon,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
    bool? hasBottomNavBar,
    double extraBottomMargin = 0.0,
    Color? customAccent,
  }) {
    HapticFeedback.lightImpact();
    _publishToast(
      message: message,
      variant: AniwaysSnackBarVariant.info,
      icon: icon ?? Icons.info_outline_rounded,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
      extraBottomMargin: extraBottomMargin,
      customAccent: customAccent,
    );
  }
}

/// Convenience top-level helper for showing a [AniwaysSnackBar].
void showAniwaysSnackBar(
  BuildContext context, {
  required String message,
  AniwaysSnackBarVariant variant = AniwaysSnackBarVariant.info,
  IconData? icon,
  String? actionLabel,
  VoidCallback? onAction,
  Duration? duration,
  bool? hasBottomNavBar,
  double extraBottomMargin = 0.0,
  Color? customAccent,
}) {
  switch (variant) {
    case AniwaysSnackBarVariant.success:
      AniwaysSnackBar.success(
        context,
        message: message,
        icon: icon,
        actionLabel: actionLabel,
        onAction: onAction,
        duration: duration,
        hasBottomNavBar: hasBottomNavBar,
        extraBottomMargin: extraBottomMargin,
        customAccent: customAccent,
      );
    case AniwaysSnackBarVariant.error:
      AniwaysSnackBar.error(
        context,
        message: message,
        icon: icon,
        actionLabel: actionLabel,
        onAction: onAction,
        duration: duration,
        hasBottomNavBar: hasBottomNavBar,
        extraBottomMargin: extraBottomMargin,
        customAccent: customAccent,
      );
    case AniwaysSnackBarVariant.info:
      AniwaysSnackBar.show(
        context,
        message: message,
        icon: icon,
        actionLabel: actionLabel,
        onAction: onAction,
        duration: duration,
        hasBottomNavBar: hasBottomNavBar,
        extraBottomMargin: extraBottomMargin,
        customAccent: customAccent,
      );
  }
}

