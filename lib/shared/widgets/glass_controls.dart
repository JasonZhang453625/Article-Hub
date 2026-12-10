import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'glass_backdrop.dart';
import 'glass_physics.dart';
import 'glass_surface.dart';

/// Option model for [GlassTabs].
class GlassTabOption<T> {
  final T value;
  final String label;
  final IconData? icon;
  final Key? key;

  const GlassTabOption({
    required this.value,
    required this.label,
    this.icon,
    this.key,
  });
}

/// Horizontal Liquid Glass segmented control modeled on `GlassTabs` +
/// `GlassLens` in liquidglass.onemorethink.dev:
/// - Translucent well track (`bg-black/[0.055]` light / `bg-white/[0.08]` dark)
/// - Crisp resting white/dark pill behind the active option
/// - On tap or horizontal drag, morphs smoothly into a crystal-clear magnifying
///   Liquid Glass lens (`GlassSprings.slide` / `drag`) that glides across the
///   options without greying out labels, then settles with a subtle arrival
///   shimmer on the resting pill.
class GlassTabs<T> extends StatefulWidget {
  final List<GlassTabOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;
  final bool enabled;
  final double height;
  final double borderRadius;
  final String? semanticsLabel;

  const GlassTabs({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.height = 44.0,
    this.borderRadius = 999.0,
    this.semanticsLabel,
  });

  @override
  State<GlassTabs<T>> createState() => _GlassTabsState<T>();
}

class _GlassTabsState<T> extends State<GlassTabs<T>>
    with SingleTickerProviderStateMixin {
  static const double _inset = 4.0;
  static const double _travelW = 0.08;
  static const double _travelH = 0.22;

  late final Ticker _ticker;
  Duration? _lastTick;

  final GlassSpring _x = GlassSpring(0.0);
  final GlassSpring _press = GlassSpring(0.0);
  final GlassPressLightState _arrivalLight = GlassPressLightState();

  double _lastWidth = 0.0;
  double _lastSlotWidth = 0.0;
  bool _initialized = false;
  bool _pressed = false;
  bool _wasTraveling = false;
  double? _dragX;

  int get _selectedIndex {
    final idx = widget.options.indexWhere((o) => o.value == widget.value);
    return idx < 0 ? 0 : idx;
  }

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void didUpdateWidget(GlassTabs<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.options.length != widget.options.length) {
      _initialized = false;
    }
    if (oldWidget.value != widget.value) {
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

  double _centerForIndex(int index, double slotW, int count, bool rtl) {
    final physical = rtl ? count - 1 - index : index;
    return _inset + (physical + 0.5) * slotW;
  }

  void _snapToSelected() {
    if (_lastSlotWidth <= 0) return;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    _x.snap(
      _centerForIndex(_selectedIndex, _lastSlotWidth, widget.options.length, rtl),
    );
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

    if (!mounted || _lastSlotWidth <= 0 || widget.options.isEmpty) {
      _ticker.stop();
      return;
    }

    final reduced = MediaQuery.disableAnimationsOf(context);
    final count = widget.options.length;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final target = _centerForIndex(_selectedIndex, _lastSlotWidth, count, rtl);

    if (reduced) {
      _x.snap(target);
      _press.snap(0.0);
      _arrivalLight.reset();
      _wasTraveling = false;
      _ticker.stop();
      _lastTick = null;
      setState(() {});
      return;
    }

    final dragging = _dragX != null;
    final minX = _inset + _lastSlotWidth * 0.5;
    final maxX = _lastWidth - _inset - _lastSlotWidth * 0.5;
    final goal = dragging ? _dragX!.clamp(minX, maxX) : target;

    final spring = dragging ? GlassSprings.drag : GlassSprings.slide;
    final xMoving = _x.step(goal, spring, dt);

    final traveling = !dragging && (_x.x - goal).abs() > _lastSlotWidth * 0.06;
    if (_wasTraveling && !traveling && !_pressed && !dragging) {
      _arrivalLight.triggerBrief(
        Offset.zero,
        Size(_lastSlotWidth, widget.height - _inset * 2),
      );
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

  void _commitAt(double localDx, double slotW, bool rtl) {
    if (!widget.enabled || slotW <= 0 || widget.options.isEmpty) return;
    final count = widget.options.length;
    final physical = ((localDx - _inset) / slotW).floor().clamp(0, count - 1);
    final index = rtl ? count - 1 - physical : physical;
    final next = widget.options[index].value;
    if (next != widget.value) {
      widget.onChanged(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final count = widget.options.length;
    final selectedIdx = _selectedIndex;

    final trackColor = dark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.055);
    final restingPillColor = dark
        ? const Color(0xFF2B3947)
        : const Color(0xFFFFFFFF);
    final selectedFg = dark
        ? const Color(0xFFFFFFFF)
        : const Color(0xFF10273F);
    final unselectedFg = dark
        ? const Color(0xFF9FB2C0)
        : const Color(0xFF5A7180);

    final innerRadius = widget.borderRadius >= 100
        ? 999.0
        : math.max(8.0, widget.borderRadius - _inset);

    Widget body = SizedBox(
      height: widget.height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: trackColor,
          borderRadius: BorderRadius.circular(widget.borderRadius),
          border: Border.all(
            color: dark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.045),
            width: 0.75,
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final innerW = math.max(1.0, width - _inset * 2);
            final slotW = innerW / math.max(1, count);
            final targetCenter = _centerForIndex(selectedIdx, slotW, count, rtl);

            if (!_initialized || (_lastWidth - width).abs() > 0.5) {
              _lastWidth = width;
              _lastSlotWidth = slotW;
              if (!_initialized || reduceMotion || !_ticker.isActive) {
                _x.snap(targetCenter);
              }
              _initialized = true;
            } else {
              _lastWidth = width;
              _lastSlotWidth = slotW;
            }

            final centerX = reduceMotion ? targetCenter : _x.x;
            final p = reduceMotion ? 0.0 : _press.x.clamp(-0.12, 1.15);
            final pc = p.clamp(0.0, 1.0);
            final pillH = widget.height - _inset * 2;
            final restLeft = (centerX - slotW * 0.5)
                .clamp(_inset, math.max(_inset, width - _inset - slotW))
                .toDouble();

            final lensW = slotW * (1.0 + _travelW * p);
            final lensH = pillH * (1.0 + _travelH * p);
            final lensLeft = centerX - lensW * 0.5;
            final lensTop = (widget.height - lensH) * 0.5;
            final lensOpacity =
                reduceMotion ? 0.0 : glassSmoothstep(0.0, 0.65, pc);
            final restOpacity = (1.0 - lensOpacity).clamp(0.0, 1.0);
            final arrivalBoost =
                (_arrivalLight.glowAmount / 1.5).clamp(0.0, 1.0);
            final showLens = !reduceMotion && lensOpacity > 0.01;

            final optionsRow = Padding(
              padding: const EdgeInsets.all(_inset),
              child: Row(
                children: [
                  for (var i = 0; i < count; i++)
                    Expanded(
                      child: _GlassTabOptionCell(
                        key: widget.options[i].key,
                        option: widget.options[i],
                        selected: i == selectedIdx,
                        enabled: widget.enabled,
                        selectedFg: selectedFg,
                        unselectedFg: unselectedFg,
                        onTap: widget.enabled
                            ? () {
                                if (widget.options[i].value != widget.value) {
                                  widget.onChanged(widget.options[i].value);
                                }
                              }
                            : null,
                      ),
                    ),
                ],
              ),
            );

            return GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: (!widget.enabled || reduceMotion)
                  ? null
                  : (details) {
                      _pressed = true;
                      _dragX = details.localPosition.dx;
                      _wake();
                      setState(() {});
                    },
              onHorizontalDragUpdate: (!widget.enabled || reduceMotion)
                  ? null
                  : (details) {
                      _dragX = details.localPosition.dx;
                      _commitAt(details.localPosition.dx, slotW, rtl);
                      _wake();
                    },
              onHorizontalDragEnd: (!widget.enabled || reduceMotion)
                  ? null
                  : (_) {
                      final pos = _dragX;
                      _dragX = null;
                      _pressed = false;
                      if (pos != null) _commitAt(pos, slotW, rtl);
                      _wake();
                      setState(() {});
                    },
              onHorizontalDragCancel: (!widget.enabled || reduceMotion)
                  ? null
                  : () {
                      _dragX = null;
                      _pressed = false;
                      _wake();
                      setState(() {});
                    },
              child: GlassBackdropGroup(
                forceCapture: !ui.ImageFilter.isShaderFilterSupported,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    // Layer 1: Crisp resting selection pill behind labels.
                    Positioned(
                      left: restLeft,
                      top: _inset,
                      width: slotW,
                      height: pillH,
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
                              borderRadius: BorderRadius.circular(innerRadius),
                              border: Border.all(
                                color: dark
                                    ? Colors.white.withValues(
                                        alpha: 0.14 + arrivalBoost * 0.16,
                                      )
                                    : Colors.black.withValues(alpha: 0.055),
                                width: 0.75,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: dark ? 0.24 : 0.075,
                                  ),
                                  blurRadius: 8 + arrivalBoost * 4,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Layer 2: Option labels & icons.
                    GlassBackdropSource(
                      repaintToken: Object.hash(selectedIdx, count, dark, widget.enabled),
                      child: optionsRow,
                    ),
                    // Layer 3: Crystal-clear magnifying Liquid Glass lens.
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
                              optics: GlassOptics.lens(press: pc, dark: dark),
                              tintColor: restingPillColor,
                              surfaceColor: dark
                                  ? const Color(0xFF1F2A35)
                                  : Colors.white,
                              borderRadius: innerRadius,
                              restHeight: pillH,
                              preferBackdropSnapshot:
                                  !ui.ImageFilter.isShaderFilterSupported,
                              canvasOverflow: const EdgeInsets.fromLTRB(
                                12,
                                10,
                                12,
                                18,
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );

    if (!widget.enabled) {
      body = Opacity(opacity: 0.48, child: body);
    }

    if (widget.semanticsLabel != null) {
      body = Semantics(
        label: widget.semanticsLabel,
        value: widget.options.isNotEmpty ? widget.options[selectedIdx].label : null,
        enabled: widget.enabled,
        child: body,
      );
    }
    return body;
  }
}

class _GlassTabOptionCell<T> extends StatelessWidget {
  final GlassTabOption<T> option;
  final bool selected;
  final bool enabled;
  final Color selectedFg;
  final Color unselectedFg;
  final VoidCallback? onTap;

  const _GlassTabOptionCell({
    super.key,
    required this.option,
    required this.selected,
    required this.enabled,
    required this.selectedFg,
    required this.unselectedFg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? selectedFg : unselectedFg;
    return Semantics(
      selected: selected,
      button: true,
      enabled: enabled,
      label: option.label,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.forbidden,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (option.icon != null) ...[
                    Icon(option.icon, size: 17, color: fg),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      option.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                        letterSpacing: -0.1,
                        color: fg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Liquid Glass toggle switch modeled on `controls/Switch.tsx` in
/// liquidglass.onemorethink.dev:
/// - iOS proportions (`60 × 28` track with `35 × 23` white pill knob)
/// - Track smoothly cross-fades to accent color as the knob crosses
/// - On press, drag, or toggle, the knob swells into a crystal-clear
///   magnifying Liquid Glass lens (`1.45×`) gliding on damped springs, then
///   settles back into a crisp white pill.
class GlassSwitch extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? activeColor;
  final String? semanticsLabel;

  const GlassSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeColor,
    this.semanticsLabel,
  });

  @override
  State<GlassSwitch> createState() => _GlassSwitchState();
}

class _GlassSwitchState extends State<GlassSwitch>
    with SingleTickerProviderStateMixin {
  static const double _trackW = 60.0;
  static const double _trackH = 28.0;
  static const double _knobW = 35.0;
  static const double _knobH = 23.0;
  static const double _pad = (_trackH - _knobH) * 0.5;
  static const double _travel = _trackW - _knobW - _pad * 2;
  static const double _lensScale = 1.46;

  static const _knobSpring = GlassSpringParams(omega: 15, zeta: 0.70);

  late final Ticker _ticker;
  Duration? _lastTick;

  late final GlassSpring _pos = GlassSpring(widget.value ? 1.0 : 0.0);
  final GlassSpring _press = GlassSpring(0.0);

  bool _pressed = false;
  bool _focused = false;
  double? _dragPos;
  double _dragStartX = 0.0;
  double _dragStartPos = 0.0;
  bool _dragMoved = false;

  bool get _enabled => widget.onChanged != null;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void didUpdateWidget(GlassSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      if (mounted && MediaQuery.disableAnimationsOf(context)) {
        _pos.snap(widget.value ? 1.0 : 0.0);
        _press.snap(0.0);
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

    if (!mounted) {
      _ticker.stop();
      return;
    }

    final reduced = MediaQuery.disableAnimationsOf(context);
    final target = _dragPos ?? (widget.value ? 1.0 : 0.0);
    if (reduced) {
      _pos.snap(target);
      _press.snap(0.0);
      _ticker.stop();
      _lastTick = null;
      setState(() {});
      return;
    }

    final dragging = _dragPos != null;
    final travelling = !dragging && (_pos.x - target).abs() > 0.08;
    final posMoving = _pos.step(
      target,
      dragging ? GlassSprings.drag : _knobSpring,
      dt,
    );
    final open = _pressed || dragging || travelling;
    final pressMoving = _press.step(open ? 1.0 : 0.0, GlassSprings.press, dt);

    if (!posMoving && !pressMoving && !open && _ticker.isActive) {
      _ticker.stop();
      _lastTick = null;
    }
    setState(() {});
  }

  void _toggle() {
    if (!_enabled) return;
    widget.onChanged?.call(!widget.value);
    _wake();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    final pos = (reduceMotion ? (widget.value ? 1.0 : 0.0) : _pos.x)
        .clamp(0.0, 1.0);
    final p = reduceMotion ? 0.0 : _press.x.clamp(-0.12, 1.15);
    final pc = p.clamp(0.0, 1.0);

    final offTrack = dark ? const Color(0xFF343C46) : const Color(0xFFC8CDD4);
    final onTrack = widget.activeColor ?? const Color(0xFF00AEEF);
    final trackColor = Color.lerp(offTrack, onTrack, pos)!;

    final knobCx = _pad + _knobW * 0.5 + pos * _travel;
    final w = glassLerp(_knobW, _knobW * _lensScale, p);
    final h = glassLerp(_knobH, _knobH * _lensScale, p);
    final left = knobCx - w * 0.5;
    final top = (_trackH - h) * 0.5;
    final lensOpacity = reduceMotion ? 0.0 : glassSmoothstep(0.0, 0.7, pc);

    Widget control = SizedBox(
      width: _trackW,
      height: _trackH,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.centerLeft,
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: trackColor,
                borderRadius: BorderRadius.circular(999),
                border: _focused
                    ? Border.all(color: const Color(0xFF3291FF), width: 2)
                    : null,
              ),
            ),
          ),
          // Resting crisp white pill knob (fades out as clear liquid lens swells).
          Positioned(
            left: left,
            top: top,
            width: w,
            height: h,
            child: IgnorePointer(
              child: Opacity(
                opacity: (1.0 - lensOpacity).clamp(0.0, 1.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: dark ? 0.34 : 0.16),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Clear magnifying liquid glass lens knob while pressed/traveling.
          if (lensOpacity > 0.01)
            Positioned(
              left: left,
              top: top,
              width: w,
              height: h,
              child: IgnorePointer(
                child: Opacity(
                  opacity: lensOpacity,
                  child: GlassSurface(
                    material: GlassMaterial.clear,
                    optics: GlassOptics.lens(press: pc, dark: dark),
                    tintColor: Colors.white,
                    surfaceColor: trackColor,
                    borderRadius: 999.0,
                    restHeight: _knobH,
                    canvasOverflow: const EdgeInsets.fromLTRB(10, 8, 10, 14),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    if (!_enabled) {
      control = Opacity(opacity: 0.42, child: control);
    }

    return Semantics(
      toggled: widget.value,
      enabled: _enabled,
      label: widget.semanticsLabel,
      child: Focus(
        canRequestFocus: _enabled,
        onFocusChange: (f) => setState(() => _focused = f),
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.space)) {
            _toggle();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: MouseRegion(
          cursor: _enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.forbidden,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _enabled ? _toggle : null,
            onHorizontalDragStart: !_enabled
                ? null
                : (details) {
                    _pressed = true;
                    _dragMoved = false;
                    _dragStartX = details.localPosition.dx;
                    _dragStartPos = widget.value ? 1.0 : 0.0;
                    _wake();
                    setState(() {});
                  },
            onHorizontalDragUpdate: !_enabled
                ? null
                : (details) {
                    final dx = details.localPosition.dx - _dragStartX;
                    if (dx.abs() > 2.5) _dragMoved = true;
                    _dragPos = (_dragStartPos + dx / _travel).clamp(0.0, 1.0);
                    _wake();
                  },
            onHorizontalDragEnd: !_enabled
                ? null
                : (details) {
                    final vx = details.velocity.pixelsPerSecond.dx;
                    final next = !_dragMoved
                        ? !widget.value
                        : (vx.abs() > 120 ? vx > 0 : (_dragPos ?? 0.0) > 0.5);
                    _dragPos = null;
                    _pressed = false;
                    if (next != widget.value) {
                      widget.onChanged?.call(next);
                    }
                    _wake();
                    setState(() {});
                  },
            onHorizontalDragCancel: !_enabled
                ? null
                : () {
                    _dragPos = null;
                    _pressed = false;
                    _wake();
                    setState(() {});
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
              child: control,
            ),
          ),
        ),
      ),
    );
  }
}

/// Clean Settings row pairing title, optional subtitle, optional leading icon,
/// and a [GlassSwitch].
class GlassSwitchTile extends StatelessWidget {
  final Widget title;
  final Widget? subtitle;
  final Widget? secondary;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final EdgeInsetsGeometry contentPadding;

  const GlassSwitchTile({
    super.key,
    required this.title,
    this.subtitle,
    this.secondary,
    required this.value,
    required this.onChanged,
    this.contentPadding = const EdgeInsets.symmetric(vertical: 8),
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => onChanged!(!value) : null,
        child: Padding(
          padding: contentPadding,
          child: Row(
            children: [
              if (secondary != null) ...[
                secondary!,
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    title,
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      subtitle!,
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              GlassSwitch(value: value, onChanged: onChanged),
            ],
          ),
        ),
      ),
    );
  }
}

/// Hero Liquid Glass range slider modeled directly on `controls/RangeSlider.tsx`
/// in liquidglass.onemorethink.dev:
/// - Smooth pill track (`8px`) with accent fill
/// - Resting crisp white capsule thumb (`34 × 20`)
/// - On press or drag, swells into a crystal-clear magnifying Liquid Glass lens
///   with velocity-driven gel squash-and-stretch, snapping cleanly to
///   [divisions] when provided.
class GlassSlider extends StatefulWidget {
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final Color? activeColor;
  final String? semanticsLabel;

  const GlassSlider({
    super.key,
    required this.value,
    this.min = 0.0,
    this.max = 1.0,
    this.divisions,
    required this.onChanged,
    this.onChangeEnd,
    this.activeColor,
    this.semanticsLabel,
  });

  @override
  State<GlassSlider> createState() => _GlassSliderState();
}

class _GlassSliderState extends State<GlassSlider>
    with SingleTickerProviderStateMixin {
  static const double _trackH = 8.0;
  static const double _restW = 34.0;
  static const double _restH = 20.0;
  static const double _lensW = 54.0;
  static const double _lensH = 30.0;
  static const double _areaH = 38.0;

  static const _valueSpring = GlassSpringParams(omega: 30, zeta: 1.0);

  late final Ticker _ticker;
  Duration? _lastTick;

  late final GlassSpring _fraction = GlassSpring(_fractionOf(widget.value));
  final GlassSpring _press = GlassSpring(0.0);
  double _stretch = 0.0;
  bool _pressed = false;
  double _currentValue = 0.0;

  bool get _enabled => widget.onChanged != null && widget.max > widget.min;

  double _fractionOf(double v) {
    if (widget.max <= widget.min) return 0.0;
    return ((v - widget.min) / (widget.max - widget.min)).clamp(0.0, 1.0);
  }

  double _quantize(double fraction) {
    final clamped = fraction.clamp(0.0, 1.0);
    if (widget.divisions != null && widget.divisions! > 0) {
      final step = (clamped * widget.divisions!).round() / widget.divisions!;
      return widget.min + step * (widget.max - widget.min);
    }
    return widget.min + clamped * (widget.max - widget.min);
  }

  @override
  void initState() {
    super.initState();
    _currentValue = widget.value;
    _ticker = createTicker(_onTick);
  }

  @override
  void didUpdateWidget(GlassSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    _currentValue = widget.value;
    if ((oldWidget.value - widget.value).abs() > 1e-6) {
      if (mounted && MediaQuery.disableAnimationsOf(context)) {
        _fraction.snap(_fractionOf(widget.value));
        _press.snap(0.0);
        _stretch = 0.0;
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

    if (!mounted) {
      _ticker.stop();
      return;
    }

    final reduced = MediaQuery.disableAnimationsOf(context);
    final target = _fractionOf(_currentValue);
    if (reduced) {
      _fraction.snap(target);
      _press.snap(0.0);
      _stretch = 0.0;
      _ticker.stop();
      _lastTick = null;
      setState(() {});
      return;
    }

    final fMoving = _fraction.step(target, _valueSpring, dt);
    final pMoving = _press.step(_pressed ? 1.0 : 0.0, GlassSprings.press, dt);

    // Velocity-driven gel squash & stretch matching RangeSlider.tsx.
    final targetStretch = (_fraction.v * 0.04).clamp(-0.08, 0.08);
    _stretch += (targetStretch - _stretch) * math.min(1.0, dt * 18.0);
    if (_stretch.abs() < 1e-4 && !fMoving) _stretch = 0.0;

    if (!fMoving && !pMoving && _stretch == 0.0 && !_pressed && _ticker.isActive) {
      _ticker.stop();
      _lastTick = null;
    }
    setState(() {});
  }

  void _updateFromDx(double dx, double width) {
    if (!_enabled || width <= 0) return;
    final usable = math.max(1.0, width - _restW);
    final f = ((dx - _restW * 0.5) / usable).clamp(0.0, 1.0);
    final next = _quantize(f);
    if ((next - _currentValue).abs() > 1e-6) {
      _currentValue = next;
      widget.onChanged?.call(next);
    }
    _wake();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    final frac = (reduceMotion ? _fractionOf(widget.value) : _fraction.x)
        .clamp(0.0, 1.0);
    final p = reduceMotion ? 0.0 : _press.x.clamp(-0.12, 1.15);
    final pc = p.clamp(0.0, 1.0);

    final trackBg = dark ? const Color(0xFF2D3640) : const Color(0xFFD5DCE3);
    final activeBg = widget.activeColor ?? const Color(0xFF00AEEF);

    final w = glassLerp(_restW, _lensW, p) * (1.0 + _stretch.abs());
    final h = glassLerp(_restH, _lensH, p) * (1.0 - _stretch.abs() * 0.45);
    final lensOpacity = reduceMotion ? 0.0 : glassSmoothstep(0.0, 0.65, pc);

    Widget slider = SizedBox(
      height: _areaH,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final inset = _restW * 0.5;
          final usable = math.max(1.0, width - _restW);
          final thumbCx = inset + frac * usable;
          final fillWidth = thumbCx.clamp(0.0, width);
          final left = (thumbCx - w * 0.5)
              .clamp(-8.0, math.max(-8.0, width - w + 8.0))
              .toDouble();
          final top = (_areaH - h) * 0.5;

          return MouseRegion(
            cursor: _enabled
                ? (_pressed
                      ? SystemMouseCursors.grabbing
                      : SystemMouseCursors.grab)
                : SystemMouseCursors.forbidden,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: !_enabled
                  ? null
                  : (details) {
                      _pressed = true;
                      _updateFromDx(details.localPosition.dx, width);
                      setState(() {});
                    },
              onTapUp: !_enabled
                  ? null
                  : (_) {
                      _pressed = false;
                      widget.onChangeEnd?.call(_currentValue);
                      _wake();
                      setState(() {});
                    },
              onTapCancel: !_enabled
                  ? null
                  : () {
                      _pressed = false;
                      _wake();
                      setState(() {});
                    },
              onHorizontalDragStart: !_enabled
                  ? null
                  : (details) {
                      _pressed = true;
                      _updateFromDx(details.localPosition.dx, width);
                      setState(() {});
                    },
              onHorizontalDragUpdate: !_enabled
                  ? null
                  : (details) => _updateFromDx(details.localPosition.dx, width),
              onHorizontalDragEnd: !_enabled
                  ? null
                  : (_) {
                      _pressed = false;
                      widget.onChangeEnd?.call(_currentValue);
                      _wake();
                      setState(() {});
                    },
              onHorizontalDragCancel: !_enabled
                  ? null
                  : () {
                      _pressed = false;
                      _wake();
                      setState(() {});
                    },
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.centerLeft,
                children: [
                  // Track well + active accent fill.
                  Positioned(
                    left: 0,
                    right: 0,
                    top: (_areaH - _trackH) * 0.5,
                    height: _trackH,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: Stack(
                        children: [
                          Positioned.fill(child: ColoredBox(color: trackBg)),
                          Positioned(
                            left: 0,
                            top: 0,
                            bottom: 0,
                            width: fillWidth,
                            child: ColoredBox(color: activeBg),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Resting crisp white pill thumb.
                  Positioned(
                    left: left,
                    top: top,
                    width: w,
                    height: h,
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: (1.0 - lensOpacity).clamp(0.0, 1.0),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: Colors.black.withValues(alpha: 0.08),
                              width: 0.75,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: dark ? 0.36 : 0.16,
                                ),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Held crystal-clear magnifying Liquid Glass lens thumb.
                  if (lensOpacity > 0.01)
                    Positioned(
                      left: left,
                      top: top,
                      width: w,
                      height: h,
                      child: IgnorePointer(
                        child: Opacity(
                          opacity: lensOpacity,
                          child: GlassSurface(
                            material: GlassMaterial.clear,
                            optics: GlassOptics.lens(press: pc, dark: dark),
                            tintColor: Colors.white,
                            surfaceColor: Color.lerp(trackBg, activeBg, 0.5),
                            borderRadius: 999.0,
                            restHeight: _restH,
                            canvasOverflow: const EdgeInsets.fromLTRB(
                              12,
                              10,
                              12,
                              18,
                            ),
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (!_enabled) {
      slider = Opacity(opacity: 0.42, child: slider);
    }

    final step = widget.divisions != null && widget.divisions! > 0
        ? (widget.max - widget.min) / widget.divisions!
        : (widget.max - widget.min) / 10;
    final increased = (widget.value + step).clamp(widget.min, widget.max);
    final decreased = (widget.value - step).clamp(widget.min, widget.max);

    return Semantics(
      slider: true,
      enabled: _enabled,
      label: widget.semanticsLabel,
      value: widget.value.toStringAsFixed(0),
      increasedValue: _enabled ? increased.toStringAsFixed(0) : null,
      decreasedValue: _enabled ? decreased.toStringAsFixed(0) : null,
      onIncrease: _enabled
          ? () {
              widget.onChanged?.call(increased);
              widget.onChangeEnd?.call(increased);
            }
          : null,
      onDecrease: _enabled
          ? () {
              widget.onChanged?.call(decreased);
              widget.onChangeEnd?.call(decreased);
            }
          : null,
      child: slider,
    );
  }
}
