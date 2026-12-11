import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../shared/widgets/glass_backdrop.dart';
import '../../shared/widgets/glass_physics.dart';
import '../../shared/widgets/glass_surface.dart';

/// Floating Liquid Glass bottom navigation dock modeled directly on
/// `GlassTabs` + `GlassLens` in liquidglass.onemorethink.dev:
/// - Outer dock: frosted liquid glass capsule refracting scrolling content
/// - At rest: crisp elevated selection pill beneath the active tab
/// - On press, drag, or tab switch: smoothly morphs (`press` spring) into a
///   crystal-clear magnifying liquid glass lens (`TRAVEL_W = 0.12`,
///   `TRAVEL_H = 0.24`, `magnify: 0.14`, `refract: 37`, `dispersion: 0.12`)
///   that glides across tabs on damped springs (`SPRINGS.slide` / `drag`),
///   flashes a brief arrival glow (`GLOW_BRIEF`), and settles cleanly back into
///   the resting pill with zero z-order popping or perpetual tickers.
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

class _GlassBottomNavigationState extends State<GlassBottomNavigation>
    with SingleTickerProviderStateMixin {
  static const double _dockInset = 5.0;
  // Exact swell ratios from `glass-lens.tsx` (`TRAVEL_W = 0.12`, `TRAVEL_H = 0.35`).
  static const double _travelW = 0.12;
  static const double _travelH = 0.35;

  late final Ticker _ticker;
  Duration? _lastTick;

  final GlassSpring _x = GlassSpring(0.0);
  final GlassSpring _press = GlassSpring(0.0);
  final GlassPressLightState _arrivalLight = GlassPressLightState();

  double _lastSlotWidth = 0.0;
  double _lastDockWidth = 0.0;
  bool _initialized = false;
  bool _pressed = false;
  bool _wasTraveling = false;
  double? _dragX;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void didUpdateWidget(GlassBottomNavigation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.destinations.length != widget.destinations.length) {
      _initialized = false;
    }
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      final reduced = mounted && MediaQuery.disableAnimationsOf(context);
      if (reduced) {
        _snapToSelected();
      } else {
        _wake();
      }
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  double _centerForIndex(int index, double slotWidth, int count, bool rtl) {
    final physical = rtl ? count - 1 - index : index;
    return _dockInset + (physical + 0.5) * slotWidth;
  }

  void _snapToSelected() {
    if (_lastSlotWidth <= 0) return;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final target = _centerForIndex(
      widget.selectedIndex,
      _lastSlotWidth,
      widget.destinations.length,
      rtl,
    );
    _x.snap(target);
    _press.snap(0.0);
    _arrivalLight.reset();
    _wasTraveling = false;
  }

  void _wake() {
    if (!mounted) return;
    if (!_ticker.isActive) {
      _lastTick = null;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == null
        ? 1.0 / 60.0
        : (elapsed - _lastTick!).inMicroseconds / 1e6;
    _lastTick = elapsed;

    if (!mounted || _lastSlotWidth <= 0) {
      _ticker.stop();
      return;
    }

    final reduced = MediaQuery.disableAnimationsOf(context);
    final count = widget.destinations.length;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final targetCenter = _centerForIndex(
      widget.selectedIndex,
      _lastSlotWidth,
      count,
      rtl,
    );

    if (reduced) {
      _x.snap(targetCenter);
      _press.snap(0.0);
      _arrivalLight.reset();
      _wasTraveling = false;
      _ticker.stop();
      _lastTick = null;
      setState(() {});
      return;
    }

    final dragging = _dragX != null;
    final minX = _dockInset + _lastSlotWidth * 0.5;
    final maxX = _lastDockWidth - _dockInset - _lastSlotWidth * 0.5;
    final goalX = dragging ? _dragX!.clamp(minX, maxX) : targetCenter;

    final spring = dragging ? GlassSprings.drag : GlassSprings.slide;
    final xMoving = _x.step(goalX, spring, dt);

    // Stay open in full crystal-clear magnifying glass while pressed, dragged,
    // or >4% of a slot away from the destination.
    final traveling = !dragging && (_x.x - goalX).abs() > _lastSlotWidth * 0.04;
    if (_wasTraveling && !traveling && !_pressed && !dragging) {
      _arrivalLight.triggerBrief(Offset.zero, Size(_lastSlotWidth, 54.0));
    }
    _wasTraveling = traveling;

    final open = _pressed || dragging || traveling;
    final pMoving = _press.step(open ? 1.0 : 0.0, GlassSprings.press, dt);
    final lMoving = _arrivalLight.step(dt, reducedMotion: false);

    final moving = xMoving || pMoving || lMoving || open;
    if (!moving && _ticker.isActive) {
      _ticker.stop();
      _lastTick = null;
    }
    setState(() {});
  }

  void _finishDrag(double slotWidth, bool rtl) {
    final pos = _dragX;
    _dragX = null;
    _pressed = false;
    if (pos != null && slotWidth > 0) {
      final count = widget.destinations.length;
      final physical = ((pos - _dockInset) / slotWidth)
          .floor()
          .clamp(0, count - 1);
      final index = rtl ? count - 1 - physical : physical;
      if (index != widget.selectedIndex) {
        widget.onDestinationSelected(index);
      }
    }
    _wake();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(11.5);
    final height = math.max(64.0, 38.0 + textScale * 2.0);
    final rtl = Directionality.of(context) == TextDirection.rtl;

    final selectedColor = dark
        ? const Color(0xFFFFFFFF)
        : const Color(0xFF10273F);
    final unselectedColor = dark
        ? const Color(0xFF9FB2C0)
        : const Color(0xFF556E7E);
    final restingPillColor = dark
        ? const Color(0xFF2B3947)
        : const Color(0xFFFFFFFF);

    return SafeArea(
      top: false,
      maintainBottomViewPadding: true,
      minimum: const EdgeInsets.fromLTRB(14, 4, 14, 10),
      child: SizedBox(
        height: height,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final dockW = constraints.maxWidth;
            final count = widget.destinations.length;
            final innerW = math.max(1.0, dockW - _dockInset * 2);
            final slotW = innerW / math.max(1, count);
            final targetCenter = _centerForIndex(
              widget.selectedIndex,
              slotW,
              count,
              rtl,
            );

            if (!_initialized || (_lastDockWidth - dockW).abs() > 0.5) {
              _lastDockWidth = dockW;
              _lastSlotWidth = slotW;
              if (!_initialized || reduceMotion || !_ticker.isActive) {
                _x.snap(targetCenter);
              }
              _initialized = true;
            } else {
              _lastDockWidth = dockW;
              _lastSlotWidth = slotW;
            }

            final centerX = reduceMotion ? targetCenter : _x.x;
            final p = reduceMotion ? 0.0 : _press.x.clamp(-0.12, 1.15);
            final pc = p.clamp(0.0, 1.0);
            final pillH = height - _dockInset * 2;
            final restLeft = (centerX - slotW * 0.5)
                .clamp(
                  _dockInset,
                  math.max(_dockInset, dockW - _dockInset - slotW),
                )
                .toDouble();

            // Swelled traveling lens dimensions (exact `glass-lens.tsx` morph).
            final lensW = slotW * (1.0 + _travelW * p);
            final lensH = pillH * (1.0 + _travelH * p);
            final lensLeft = reduceMotion ? restLeft : centerX - lensW * 0.5;
            final lensTop = reduceMotion ? _dockInset : (height - lensH) * 0.5;

            final itemsRow = Row(
              children: [
                for (var i = 0; i < count; i++)
                  Expanded(
                    child: _GlassNavItem(
                      destination: widget.destinations[i],
                      selected: i == widget.selectedIndex,
                      selectedColor: selectedColor,
                      unselectedColor: unselectedColor,
                      onTap: () => widget.onDestinationSelected(i),
                    ),
                  ),
              ],
            );

            return Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: reduceMotion
                  ? null
                  : (_) {
                      _pressed = true;
                      _wake();
                      setState(() {});
                    },
              onPointerUp: reduceMotion
                  ? null
                  : (_) {
                      if (_dragX == null) {
                        _pressed = false;
                        _wake();
                        setState(() {});
                      }
                    },
              onPointerCancel: reduceMotion
                  ? null
                  : (_) {
                      _pressed = false;
                      _dragX = null;
                      _wake();
                      setState(() {});
                    },
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragStart: reduceMotion
                    ? null
                    : (details) {
                        _pressed = true;
                        _dragX = details.localPosition.dx;
                        _wake();
                        setState(() {});
                      },
                onHorizontalDragUpdate: reduceMotion
                    ? null
                    : (details) {
                        _dragX = details.localPosition.dx;
                        _wake();
                      },
                onHorizontalDragEnd: reduceMotion
                    ? null
                    : (_) => _finishDrag(slotW, rtl),
                onHorizontalDragCancel: reduceMotion
                    ? null
                    : () {
                        _dragX = null;
                        _pressed = false;
                        _wake();
                        setState(() {});
                      },
                child: GlassBackdropGroup(
                  forceCapture: true,
                  pixelRatio: 1.75,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      // Layer 0: Unclipped soft drop shadow for the floating dock.
                      Positioned.fill(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: dark ? 0.34 : 0.12,
                                  ),
                                  blurRadius: 28,
                                  offset: const Offset(0, 10),
                                ),
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: dark ? 0.16 : 0.05,
                                  ),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      // Layer 1: Outer frosted dock (refracting the live page
                      // behind it) + destination icons & labels, captured at
                      // 2.5x resolution so the floating lens refracts and
                      // magnifies both the dock colors and crisp tab labels.
                      Positioned.fill(
                        child: GlassBackdropSource(
                          key: const ValueKey('glass-navigation-labels'),
                          repaintToken: Object.hash(
                            widget.selectedIndex,
                            count,
                            dark,
                          ),
                          child: GlassSurface(
                            material: GlassMaterial.clear,
                            optics: GlassOptics.dock(
                              dark: dark,
                              showShadow: false,
                            ),
                            tintColor: dark
                                ? const Color(0xFF1B242E)
                                : Colors.white,
                            borderRadius: 999.0,
                            restHeight: height,
                            canvasOverflow: EdgeInsets.zero,
                            child: itemsRow,
                          ),
                        ),
                      ),
                      // Layer 2: Always-live refracting Liquid Glass lens pill
                      // over the active tab. At rest it sits cleanly over the
                      // selected tab with subtle bevel refraction & specular
                      // rim; on press, drag, or switch it swells (+12% W,
                      // +35% H) into full crystal-clear magnifying glass.
                      Positioned(
                        key: GlassBottomNavigation.selectionKey,
                        left: lensLeft,
                        top: lensTop,
                        width: reduceMotion ? slotW : lensW,
                        height: reduceMotion ? pillH : lensH,
                        child: IgnorePointer(
                          child: GlassSurface(
                            material: GlassMaterial.clear,
                            optics: GlassOptics.lens(press: pc, dark: dark),
                            tintColor: restingPillColor,
                            surfaceColor: dark
                                ? const Color(0xFF1B242E)
                                : const Color(0xFFF3F6F9),
                            borderRadius: 999.0,
                            restHeight: pillH,
                            glowCenter: _arrivalLight.glowLocal,
                            glowRadius: _arrivalLight.glowRadius,
                            glowAmount: _arrivalLight.glowAmount,
                            preferBackdropSnapshot: true,
                            canvasOverflow: const EdgeInsets.fromLTRB(
                              16,
                              14,
                              16,
                              24,
                            ),
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _GlassNavItem extends StatelessWidget {
  final NavigationDestination destination;
  final bool selected;
  final Color selectedColor;
  final Color unselectedColor;
  final VoidCallback onTap;

  const _GlassNavItem({
    required this.destination,
    required this.selected,
    required this.selectedColor,
    required this.unselectedColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? selectedColor : unselectedColor;
    final iconWidget = (selected && destination.selectedIcon != null)
        ? destination.selectedIcon!
        : destination.icon;

    return Semantics(
      selected: selected,
      button: true,
      label: destination.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                IconTheme.merge(
                  data: IconThemeData(size: 22, color: fg),
                  child: iconWidget,
                ),
                const SizedBox(height: 3),
                Text(
                  destination.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.1,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    letterSpacing: -0.1,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
