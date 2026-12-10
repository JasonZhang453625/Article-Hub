import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../shared/widgets/glass_backdrop.dart';
import '../../shared/widgets/glass_surface.dart';

class GlassBottomNavigation extends StatefulWidget {
  final int selectedIndex;
  final List<NavigationDestination> destinations;
  final ValueChanged<int> onDestinationSelected;

  const GlassBottomNavigation({
    super.key,
    required this.selectedIndex,
    required this.destinations,
    required this.onDestinationSelected,
  });

  static const selectionKey = ValueKey('glass-navigation-selection');

  @override
  State<GlassBottomNavigation> createState() => _GlassBottomNavigationState();
}

class _GlassBottomNavigationState extends State<GlassBottomNavigation> {
  static const _travelTime = Duration(milliseconds: 380);

  bool _traveling = false;
  double? _dragX;
  Timer? _settle;

  @override
  void didUpdateWidget(GlassBottomNavigation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      _traveling = true;
      _scheduleSettle();
    }
  }

  @override
  void dispose() {
    _settle?.cancel();
    super.dispose();
  }

  void _scheduleSettle() {
    _settle?.cancel();
    _settle = Timer(_travelTime, () {
      if (mounted && _dragX == null) setState(() => _traveling = false);
    });
  }

  void _finishDrag(double slotWidth, bool rtl) {
    final position = _dragX;
    setState(() => _dragX = null);
    _scheduleSettle();
    if (position == null) return;
    final count = widget.destinations.length;
    final physical = (position / slotWidth).floor().clamp(0, count - 1);
    final index = rtl ? count - 1 - physical : physical;
    if (index != widget.selectedIndex) widget.onDestinationSelected(index);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final height = math.max(
      64.0,
      40.0 + MediaQuery.textScalerOf(context).scale(12) * 2,
    );
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration = reduceMotion ? Duration.zero : _travelTime;
    final moving = !reduceMotion && (_traveling || _dragX != null);
    final selectedColor = dark
        ? const Color(0xFFB6EBFF)
        : const Color(0xFF103F5B);
    final restingColor = dark
        ? const Color(0xFFDAEAF5)
        : const Color(0xFF214359);

    return SafeArea(
      top: false,
      maintainBottomViewPadding: true,
      minimum: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: GlassSurface(
        tone: GlassTone.clear,
        effect: GlassEffect.liquid,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final count = widget.destinations.length;
            final slotWidth = constraints.maxWidth / count;
            final rtl = Directionality.of(context) == TextDirection.rtl;
            final dragX = _dragX;
            final fromLeading = dragX == null
                ? null
                : rtl
                ? constraints.maxWidth - dragX
                : dragX;
            final start = fromLeading == null
                ? widget.selectedIndex * slotWidth + 6
                : (fromLeading - slotWidth / 2 + 6).clamp(
                    6.0,
                    constraints.maxWidth - slotWidth + 6,
                  );
            final selection = AnimatedPositionedDirectional(
              key: GlassBottomNavigation.selectionKey,
              duration: !reduceMotion && dragX != null
                  ? Duration.zero
                  : duration,
              curve: const Cubic(0.20, 0.80, 0.28, 1.0),
              start: start,
              top: moving ? 2 : 5,
              bottom: moving ? 2 : 5,
              width: slotWidth - 12,
              child: IgnorePointer(
                child: GlassSurface(
                  tone: moving ? GlassTone.clear : GlassTone.selected,
                  effect: moving ? GlassEffect.liquid : GlassEffect.flat,
                  child: const SizedBox.expand(),
                ),
              ),
            );
            final navigation = NavigationBarTheme(
              data: NavigationBarThemeData(
                iconTheme: WidgetStateProperty.resolveWith(
                  (states) => IconThemeData(
                    size: 23,
                    color: states.contains(WidgetState.selected)
                        ? selectedColor
                        : restingColor,
                  ),
                ),
                labelTextStyle: WidgetStateProperty.resolveWith(
                  (states) => theme.textTheme.labelMedium?.copyWith(
                    fontSize: 12,
                    height: 1.1,
                    fontWeight: states.contains(WidgetState.selected)
                        ? FontWeight.w700
                        : FontWeight.w600,
                    color: states.contains(WidgetState.selected)
                        ? selectedColor
                        : restingColor,
                  ),
                ),
              ),
              child: NavigationBar(
                height: height,
                animationDuration: duration,
                selectedIndex: widget.selectedIndex,
                onDestinationSelected: widget.onDestinationSelected,
                destinations: widget.destinations,
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                shadowColor: Colors.transparent,
                indicatorColor: Colors.transparent,
                elevation: 0,
                labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              ),
            );
            return GestureDetector(
              onHorizontalDragStart: reduceMotion
                  ? null
                  : (details) {
                      _settle?.cancel();
                      setState(() {
                        _traveling = true;
                        _dragX = details.localPosition.dx;
                      });
                    },
              onHorizontalDragUpdate: reduceMotion
                  ? null
                  : (details) {
                      setState(() => _dragX = details.localPosition.dx);
                    },
              onHorizontalDragEnd: reduceMotion
                  ? null
                  : (_) => _finishDrag(slotWidth, rtl),
              onHorizontalDragCancel: reduceMotion
                  ? null
                  : () {
                      setState(() => _dragX = null);
                      _scheduleSettle();
                    },
              child: GlassBackdropGroup(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (!moving) selection,
                    GlassBackdropSource(
                      key: const ValueKey('glass-navigation-labels'),
                      child: navigation,
                    ),
                    if (moving) selection,
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
