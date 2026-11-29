import 'package:flutter/material.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

/// Material 3 Expressive floating pull-to-refresh wrapper.
///
/// Uses Flutter's [RefreshIndicator.noSpinner] for scroll/overscroll physics
/// without pushing the child down (preserving full-bleed headers such as
/// `FeaturedCarousel`), while rendering a floating contained
/// [M3ELoadingIndicator] overlay.
class AniwaysRefreshIndicator extends StatefulWidget {
  const AniwaysRefreshIndicator({
    super.key,
    required this.onRefresh,
    required this.child,
    this.notificationPredicate = defaultScrollNotificationPredicate,
    this.edgeOffset,
    this.displacement = 24.0,
  });

  final Future<void> Function() onRefresh;
  final Widget child;
  final ScrollNotificationPredicate notificationPredicate;
  final double? edgeOffset;
  final double displacement;

  @override
  State<AniwaysRefreshIndicator> createState() =>
      _AniwaysRefreshIndicatorState();
}

class _AniwaysRefreshIndicatorState extends State<AniwaysRefreshIndicator> {
  RefreshIndicatorStatus? _status;
  double _pullProgress = 0.0;

  void _onStatusChange(RefreshIndicatorStatus? status) {
    if (!mounted) return;
    setState(() {
      _status = status;
      if (status == null || status == RefreshIndicatorStatus.canceled) {
        _pullProgress = 0.0;
      } else if (status == RefreshIndicatorStatus.armed ||
          status == RefreshIndicatorStatus.refresh ||
          status == RefreshIndicatorStatus.snap) {
        _pullProgress = 1.0;
      }
    });
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (!widget.notificationPredicate(notification)) return false;
    if (_status == RefreshIndicatorStatus.drag &&
        notification is ScrollUpdateNotification) {
      final over = -notification.metrics.pixels;
      if (over > 0) {
        final next = (over / 80.0).clamp(0.0, 1.0);
        if ((next - _pullProgress).abs() > 0.02) {
          setState(() => _pullProgress = next);
        }
      }
    } else if (_status == RefreshIndicatorStatus.drag &&
        notification is OverscrollNotification &&
        notification.overscroll < 0) {
      final next = (_pullProgress + (-notification.overscroll / 120.0))
          .clamp(0.0, 1.0);
      if ((next - _pullProgress).abs() > 0.02) {
        setState(() => _pullProgress = next);
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final topOffset =
        (widget.edgeOffset ?? MediaQuery.paddingOf(context).top) +
        widget.displacement;
    final isVisible =
        _status != null && _status != RefreshIndicatorStatus.done;
    final isRefreshing = _status == RefreshIndicatorStatus.refresh ||
        _status == RefreshIndicatorStatus.snap;
    final scale = isRefreshing
        ? 1.0
        : (isVisible ? _pullProgress.clamp(0.0, 1.0) : 0.0);

    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _onScrollNotification,
          child: RefreshIndicator.noSpinner(
            onRefresh: widget.onRefresh,
            notificationPredicate: widget.notificationPredicate,
            onStatusChange: _onStatusChange,
            child: widget.child,
          ),
        ),
        Positioned(
          top: topOffset,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: Center(
              child: AnimatedScale(
                scale: scale,
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutBack,
                child: AnimatedOpacity(
                  opacity: isVisible && scale > 0.05 ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 140),
                  child: Material(
                    color: cs.primaryContainer,
                    elevation: 3,
                    shape: const CircleBorder(),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: M3ELoadingIndicator(
                        variant: M3ELoadingIndicatorVariant.contained,
                        size: 44,
                        color: cs.onPrimaryContainer,
                        containerColor: cs.primaryContainer,
                        rotationTurns: isRefreshing ? null : _pullProgress * 0.75,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
