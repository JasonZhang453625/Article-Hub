import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../shared/widgets/glass_surface.dart';

class GlassBottomNavigation extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final height = math.max(
      64.0,
      40.0 + MediaQuery.textScalerOf(context).scale(12) * 2,
    );
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 240);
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
            final slotWidth = constraints.maxWidth / destinations.length;
            return Stack(
              alignment: Alignment.center,
              children: [
                AnimatedPositionedDirectional(
                  key: selectionKey,
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  start: selectedIndex * slotWidth + 6,
                  top: 5,
                  bottom: 5,
                  width: slotWidth - 12,
                  child: const IgnorePointer(
                    child: GlassSurface(
                      tone: GlassTone.selected,
                      child: SizedBox.expand(),
                    ),
                  ),
                ),
                NavigationBarTheme(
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
                    selectedIndex: selectedIndex,
                    onDestinationSelected: onDestinationSelected,
                    destinations: destinations,
                    backgroundColor: Colors.transparent,
                    surfaceTintColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    indicatorColor: Colors.transparent,
                    elevation: 0,
                    labelBehavior:
                        NavigationDestinationLabelBehavior.alwaysShow,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
