import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../shared/widgets/glass_backdrop.dart';
import '../../shared/widgets/glass_physics.dart';
import '../../shared/widgets/glass_surface.dart';

/// Vertical Liquid Glass navigation rail for desktop/tablet layouts, modeled on
/// `GlassTabs(orientation: 'vertical')` + `GlassLens` in
/// liquidglass.onemorethink.dev:
/// - Floating frosted glass vertical capsule with concentric rounded corners
/// - Resting high-contrast elevated pill behind the selected destination
/// - Swells into a crystal-clear magnifying Liquid Glass lens that glides
///   vertically on damped springs (`SPRINGS.slide` / `drag`) on tap or vertical
///   drag, refracting and magnifying the icons and labels underneath, then
///   flashes a brief arrival glow (`GLOW_BRIEF`) and settles at rest.
class GlassNavigationRail extends StatefulWidget {
  final int selectedIndex;
  final List<NavigationDestination> destinations;
  final ValueChanged<int> onDestinationSelected;
  final Widget? leading;

  const GlassNavigationRail({
    super.key,
    required this.selectedIndex,
    required this.destinations,
    required this.onDestinationSelected,
    this.leading,
  });

  static const selectionKey = ValueKey('glass-rail-selection');

  @override
  State<GlassNavigationRail> createState() => _GlassNavigationRailState();
}

class _GlassNavigationRailState extends State<GlassNavigationRail>
    with SingleTickerProviderStateMixin {
  static const double _railWidth = 80.0;
  static const double _trackInset = 6.0;
  static const double _slotHeight = 64.0;
  static const double _slotGap = 4.0;
  static const double _travelW = 0.22;
  static const double _travelH = 0.12;

  late final Ticker _ticker;
  Duration? _lastTick;

  final GlassSpring _y = GlassSpring(0.0);
  final GlassSpring _press = GlassSpring(0.0);
  final GlassPressLightState _arrivalLight = GlassPressLightState();

  bool _initialized = false;
  bool _pressed = false;
  bool _wasTraveling = false;
  double? _dragY;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void didUpdateWidget(GlassNavigationRail oldWidget) {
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

  double get _slotStride => _slotHeight + _slotGap;

  double _centerForIndex(int index) {
    return _trackInset + index * _slotStride + _slotHeight * 0.5;
  }

  void _snapToSelected() {
    _y.snap(_centerForIndex(widget.selectedIndex));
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

    if (!mounted || widget.destinations.isEmpty) {
      _ticker.stop();
      return;
    }

    final reduced = MediaQuery.disableAnimationsOf(context);
    final count = widget.destinations.length;
    final targetCenter = _centerForIndex(widget.selectedIndex);

    if (reduced) {
      _y.snap(targetCenter);
      _press.snap(0.0);
      _arrivalLight.reset();
      _wasTraveling = false;
      _ticker.stop();
      _lastTick = null;
      setState(() {});
      return;
    }

    final dragging = _dragY != null;
    final minY = _centerForIndex(0);
    final maxY = _centerForIndex(count - 1);
    final goalY = dragging ? _dragY!.clamp(minY, maxY) : targetCenter;

    final spring = dragging ? GlassSprings.drag : GlassSprings.slide;
    final yMoving = _y.step(goalY, spring, dt);

    final traveling = !dragging && (_y.x - goalY).abs() > _slotHeight * 0.06;
    if (_wasTraveling && !traveling && !_pressed && !dragging) {
      _arrivalLight.triggerBrief(
        Offset.zero,
        const Size(_railWidth - _trackInset * 2, _slotHeight),
      );
    }
    _wasTraveling = traveling;

    final open = _pressed || dragging || traveling;
    final pMoving = _press.step(open ? 1.0 : 0.0, GlassSprings.press, dt);
    final lMoving = _arrivalLight.step(dt, reducedMotion: false);

    final moving = yMoving || pMoving || lMoving || open;
    if (!moving && _ticker.isActive) {
      _ticker.stop();
      _lastTick = null;
    }
    setState(() {});
  }

  void _finishDrag() {
    final pos = _dragY;
    _dragY = null;
    _pressed = false;
    if (pos != null && widget.destinations.isNotEmpty) {
      final count = widget.destinations.length;
      final index = ((pos - _trackInset) / _slotStride)
          .floor()
          .clamp(0, count - 1);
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
    final count = widget.destinations.length;
    final targetCenter = _centerForIndex(widget.selectedIndex);

    if (!_initialized) {
      _y.snap(targetCenter);
      _initialized = true;
    }

    final centerY = reduceMotion ? targetCenter : _y.x;
    final p = reduceMotion ? 0.0 : _press.x.clamp(-0.12, 1.15);
    final pc = p.clamp(0.0, 1.0);

    final selectedColor = dark
        ? const Color(0xFFFFFFFF)
        : const Color(0xFF10273F);
    final unselectedColor = dark
        ? const Color(0xFF9FB2C0)
        : const Color(0xFF556E7E);
    final restingPillColor = dark
        ? const Color(0xFF2B3947)
        : const Color(0xFFFFFFFF);

    final trackHeight =
        _trackInset * 2 +
        count * _slotHeight +
        math.max(0, count - 1) * _slotGap;
    final pillW = _railWidth - _trackInset * 2;
    final restTop = (centerY - _slotHeight * 0.5)
        .clamp(_trackInset, math.max(_trackInset, trackHeight - _trackInset - _slotHeight))
        .toDouble();

    final lensW = pillW * (1.0 + _travelW * p);
    final lensH = _slotHeight * (1.0 + _travelH * p);
    final lensLeft = (_railWidth - lensW) * 0.5;
    final lensTop = centerY - lensH * 0.5;
    final lensOpacity = reduceMotion ? 0.0 : glassSmoothstep(0.0, 0.65, pc);
    final restOpacity = (1.0 - lensOpacity).clamp(0.0, 1.0);
    final arrivalBoost = (_arrivalLight.glowAmount / 1.5).clamp(0.0, 1.0);
    final showLens = !reduceMotion && lensOpacity > 0.01;

    final itemsColumn = Padding(
      padding: const EdgeInsets.all(_trackInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) const SizedBox(height: _slotGap),
            SizedBox(
              width: pillW,
              height: _slotHeight,
              child: _GlassRailItem(
                destination: widget.destinations[i],
                selected: i == widget.selectedIndex,
                selectedColor: selectedColor,
                unselectedColor: unselectedColor,
                dark: dark,
                onTap: () => widget.onDestinationSelected(i),
              ),
            ),
          ],
        ],
      ),
    );

    return SafeArea(
      right: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
        child: SizedBox(
          width: _railWidth,
          child: Column(
            children: [
              if (widget.leading != null) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 14),
                  child: widget.leading!,
                ),
              ],
              GlassSurface(
                material: GlassMaterial.clear,
                optics: GlassOptics.dock(dark: dark),
                tintColor: dark ? const Color(0xFF1B242E) : Colors.white,
                borderRadius: 26.0,
                restHeight: _slotHeight,
                canvasOverflow: const EdgeInsets.fromLTRB(14, 12, 16, 22),
                child: SizedBox(
                  width: _railWidth,
                  height: trackHeight,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onVerticalDragStart: reduceMotion
                        ? null
                        : (details) {
                            _pressed = true;
                            _dragY = details.localPosition.dy;
                            _wake();
                            setState(() {});
                          },
                    onVerticalDragUpdate: reduceMotion
                        ? null
                        : (details) {
                            _dragY = details.localPosition.dy;
                            _wake();
                          },
                    onVerticalDragEnd: reduceMotion
                        ? null
                        : (_) => _finishDrag(),
                    onVerticalDragCancel: reduceMotion
                        ? null
                        : () {
                            _dragY = null;
                            _pressed = false;
                            _wake();
                            setState(() {});
                          },
                    child: GlassBackdropGroup(
                      forceCapture: !ui.ImageFilter.isShaderFilterSupported,
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.topCenter,
                        children: [
                          // Layer 1: Crisp resting selection pill behind icons (carries arrival glow).
                          Positioned(
                            key: GlassNavigationRail.selectionKey,
                            left: _trackInset,
                            top: restTop,
                            width: pillW,
                            height: _slotHeight,
                            child: IgnorePointer(
                              child: Opacity(
                                opacity: restOpacity,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Color.lerp(
                                      restingPillColor,
                                      Colors.white,
                                      arrivalBoost * (dark ? 0.14 : 0.25),
                                    ),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: dark
                                          ? Colors.white.withValues(
                                              alpha: 0.14 + arrivalBoost * 0.18,
                                            )
                                          : Colors.black.withValues(
                                              alpha: 0.05,
                                            ),
                                      width: 0.75,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: dark ? 0.28 : 0.08,
                                        ),
                                        blurRadius: 10 + arrivalBoost * 4,
                                        offset: const Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Layer 2: Icons & labels captured so traveling lens magnifies them.
                          GlassBackdropSource(
                            repaintToken: Object.hash(
                              widget.selectedIndex,
                              count,
                              dark,
                            ),
                            child: itemsColumn,
                          ),
                          // Layer 3: Traveling crystal-clear magnifying Liquid Glass lens.
                          if (showLens)
                            Positioned(
                              left: lensLeft,
                              top: lensTop,
                              width: lensW,
                              height: lensH,
                              child: IgnorePointer(
                                child: Opacity(
                                  opacity: lensOpacity,
                                  child: GlassSurface(
                                    material: GlassMaterial.clear,
                                    optics: GlassOptics.lens(
                                      press: pc,
                                      dark: dark,
                                    ),
                                    tintColor: restingPillColor,
                                    surfaceColor: dark
                                        ? const Color(0xFF1F2A35)
                                        : Colors.white,
                                    borderRadius: 22.0,
                                    restHeight: _slotHeight,
                                    preferBackdropSnapshot:
                                        !ui.ImageFilter.isShaderFilterSupported,
                                    canvasOverflow: const EdgeInsets.fromLTRB(
                                      14,
                                      12,
                                      14,
                                      20,
                                    ),
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlassRailItem extends StatefulWidget {
  final NavigationDestination destination;
  final bool selected;
  final Color selectedColor;
  final Color unselectedColor;
  final bool dark;
  final VoidCallback onTap;

  const _GlassRailItem({
    required this.destination,
    required this.selected,
    required this.selectedColor,
    required this.unselectedColor,
    required this.dark,
    required this.onTap,
  });

  @override
  State<_GlassRailItem> createState() => _GlassRailItemState();
}

class _GlassRailItemState extends State<_GlassRailItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final fg = widget.selected || _hovered
        ? widget.selectedColor
        : widget.unselectedColor;
    final iconWidget = (widget.selected && widget.destination.selectedIcon != null)
        ? widget.destination.selectedIcon!
        : widget.destination.icon;

    return Semantics(
      selected: widget.selected,
      button: true,
      label: widget.destination.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              color: _hovered && !widget.selected
                  ? (widget.dark
                        ? Colors.white.withValues(alpha: 0.06)
                        : Colors.black.withValues(alpha: 0.04))
                  : Colors.transparent,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                IconTheme.merge(
                  data: IconThemeData(size: 22, color: fg),
                  child: iconWidget,
                ),
                const SizedBox(height: 4),
                Text(
                  widget.destination.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.1,
                    fontWeight: widget.selected
                        ? FontWeight.w700
                        : FontWeight.w600,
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
