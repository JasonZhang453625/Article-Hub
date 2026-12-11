import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'glass_physics.dart';
import 'glass_surface.dart';

/// Liquid Glass Select faithful to `GlassSelect` (`tempo: "quick"`) in
/// `liquidglass.onemorethink.dev/docs`:
/// - Pill trigger (`h-12`, `pl-5 pr-4`, static `opacity-60` chevron, press swell
///   + touch glow, subtle sag toward the emerging popup, settle swell on close).
/// - Exact-width frosted glass popup (`matchWidth: true`, `sideOffset: 12`,
///   `rounded-3xl`, `p-1.5`) emerging out of the trigger with a thinning gooey
///   liquid-glass neck on Emil Kowalski's `quick` tempo (~250ms open / ~200ms
///   close: `openSpeed = 11 * 2.12`, `closeSpeed = 26 * 1.12`).
/// - Borderless `h-10` (`40px`) `rounded-2xl` (`16px`) items cascading in with
///   subtle `bg-black/8` / `bg-white/12` highlight and `font-semibold` active
///   weight (no radio circles).
class AnimatedDropdownButton<T> extends StatefulWidget {
  final T value;
  final List<T> options;
  final String? Function(T value) labelOf;
  final ValueChanged<T> onChanged;
  final String? hint;

  const AnimatedDropdownButton({
    super.key,
    required this.value,
    required this.options,
    required this.labelOf,
    required this.onChanged,
    this.hint,
  });

  @override
  State<AnimatedDropdownButton<T>> createState() =>
      _AnimatedDropdownButtonState<T>();
}

class _AnimatedDropdownButtonState<T> extends State<AnimatedDropdownButton<T>>
    with SingleTickerProviderStateMixin {
  static const double _height = 48.0;
  static const double _pressScale = 1.045;
  static const double _hoverScale = 1.02;
  static const double _maxGrowPx = 6.0;
  static const double _settleSeconds = 0.16;

  final GlobalKey _triggerKey = GlobalKey();
  final FocusNode _focusNode = FocusNode();
  late final Ticker _ticker;
  Duration? _lastTick;

  final GlassSpring _swPress = GlassSpring(0.0);
  final GlassSpring _swScale = GlassSpring(1.0);
  final GlassPressLightState _light = GlassPressLightState();

  bool _hovered = false;
  bool _pressed = false;
  bool _open = false;
  bool _closing = false;
  double _settleRemaining = 0.0;
  double _triggerSagY = 0.0;

  OverlayEntry? _overlayEntry;
  final GlobalKey<_GlassSelectOverlayState<T>> _overlayKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _focusNode
      ..removeListener(_onFocusChanged)
      ..dispose();
    _overlayEntry?.remove();
    _overlayEntry = null;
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
        : ((elapsed - _lastTick!).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _lastTick = elapsed;

    final reduced = mounted && MediaQuery.disableAnimationsOf(context);
    if (reduced) {
      _swPress.snap(0.0);
      _swScale.snap(1.0);
      _light.reset();
      _settleRemaining = 0.0;
      if (_ticker.isActive) {
        _ticker.stop();
        _lastTick = null;
      }
      if (mounted) setState(() {});
      return;
    }

    final shut = !_open;
    final greeting = _settleRemaining > 0 && shut;
    if (_settleRemaining > 0) {
      _settleRemaining = math.max(0.0, _settleRemaining - dt);
    }

    final box = _triggerKey.currentContext?.findRenderObject();
    final width = box is RenderBox && box.hasSize ? box.size.width : 200.0;
    final maxScale = 1.0 + (2.0 * _maxGrowPx) / math.max(width, 1.0);
    final down = _pressed && shut;
    final hov = (_hovered || greeting) && shut;
    final targetScale = down
        ? math.min(_pressScale, maxScale)
        : hov
        ? math.min(_hoverScale, maxScale)
        : 1.0;

    var moving = false;
    if (_swPress.step(down ? 1.0 : 0.0, GlassSprings.press, dt)) moving = true;
    if (_swScale.step(targetScale, GlassSprings.press, dt)) moving = true;
    if (_light.step(dt, reducedMotion: false)) moving = true;
    if (_settleRemaining > 0) moving = true;

    if (!moving && _ticker.isActive) {
      _ticker.stop();
      _lastTick = null;
    }
    if (mounted) setState(() {});
  }

  void _onFocusChanged() {
    if (!_focusNode.hasFocus && _open && !_closing) {
      _beginClose();
    }
  }

  void _toggleMenu() {
    if (_open && !_closing) {
      _beginClose();
    } else if (!_open) {
      _openMenu();
    }
  }

  void _openMenu() {
    if (_open) return;
    final box = _triggerKey.currentContext?.findRenderObject() as RenderBox?;
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayBox = overlay.context.findRenderObject() as RenderBox?;
    if (box == null || overlayBox == null || !box.attached) return;

    final rect =
        box.localToGlobal(Offset.zero, ancestor: overlayBox) & box.size;
    setState(() {
      _open = true;
      _closing = false;
      _pressed = false;
    });
    _wake();

    _overlayEntry = OverlayEntry(
      builder: (_) => _GlassSelectOverlay<T>(
        key: _overlayKey,
        triggerRect: rect,
        value: widget.value,
        options: widget.options,
        labelOf: widget.labelOf,
        onChanged: widget.onChanged,
        onTriggerSag: _updateTriggerSag,
        onRequestClose: _beginClose,
        onClosed: _finishClose,
      ),
    );
    overlay.insert(_overlayEntry!);
  }

  void _updateTriggerSag(double sagY) {
    if (!mounted) return;
    if ((sagY - _triggerSagY).abs() < 0.05) return;
    setState(() => _triggerSagY = sagY);
  }

  void _beginClose() {
    if (!_open || _closing) return;
    _closing = true;
    final overlayState = _overlayKey.currentState;
    if (overlayState != null) {
      overlayState.startClosing();
    } else {
      _finishClose();
    }
  }

  void _finishClose() {
    _overlayEntry?.remove();
    _overlayEntry = null;
    if (!mounted) return;
    setState(() {
      _open = false;
      _closing = false;
      _triggerSagY = 0.0;
      _settleRemaining = _settleSeconds;
    });
    _wake();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final label = widget.labelOf(widget.value) ?? widget.hint ?? '';
    final fg = isDark ? Colors.white : const Color(0xFF171717);
    final scaleVal = _swScale.x.clamp(0.95, 1.08);

    // Tight upward-shifted shadow specifically for Settings Select triggers so
    // the drop shadow hugs the pill cleanly without bleeding onto controls below.
    final optics = GlassOptics.input(
      dark: isDark,
      shadowOffset: 7.0,
      shadowSoftness: 24.0,
    );

    return Focus(
      focusNode: _focusNode,
      child: Semantics(
        button: true,
        label: widget.hint ?? label,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) {
            _hovered = true;
            _wake();
          },
          onExit: (_) {
            _hovered = false;
            _wake();
          },
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (event) {
              if (_open) return;
              _pressed = true;
              if (!MediaQuery.disableAnimationsOf(context)) {
                final box = _triggerKey.currentContext?.findRenderObject();
                final size = box is RenderBox && box.hasSize
                    ? box.size
                    : const Size(240, _height);
                final local =
                    event.localPosition -
                    Offset(size.width * 0.5, size.height * 0.5);
                _light.pressDown(local, size, isButton: true);
                _wake();
              } else {
                setState(() {});
              }
            },
            onPointerUp: (_) {
              _pressed = false;
              _light.release();
              _wake();
            },
            onPointerCancel: (_) {
              _pressed = false;
              _light.release();
              _wake();
            },
            child: GestureDetector(
              key: _triggerKey,
              behavior: HitTestBehavior.opaque,
              onTap: _toggleMenu,
              child: Transform.translate(
                offset: Offset(0, _triggerSagY),
                child: Transform.scale(
                  scale: scaleVal,
                  child: GlassSurface(
                    material: GlassMaterial.clear,
                    optics: optics,
                    tintColor: isDark ? const Color(0xFF1F2730) : Colors.white,
                    borderRadius: 999.0,
                    restHeight: _height,
                    glowCenter: _light.glowLocal,
                    glowRadius: _light.glowRadius,
                    glowAmount: _light.glowAmount,
                    lightCenter: _light.lightLocal,
                    lightRadius: _light.lightRadius,
                    lightStrength: _light.lightStrength,
                    canvasOverflow: const EdgeInsets.fromLTRB(12, 8, 12, 14),
                    child: SizedBox(
                      height: _height,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 20, right: 16),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                label,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                  color: fg,
                                  letterSpacing: -0.1,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 18,
                              color: fg.withValues(alpha: 0.6),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Gooey Liquid Glass Select popup overlay implementing `GlassPopup` with
/// `QUICK.stretch` (`open = 2.12x`, `close = 1.12x`: ~250ms open / ~200ms close).
class _GlassSelectOverlay<T> extends StatefulWidget {
  final Rect triggerRect;
  final T value;
  final List<T> options;
  final String? Function(T value) labelOf;
  final ValueChanged<T> onChanged;
  final ValueChanged<double> onTriggerSag;
  final VoidCallback onRequestClose;
  final VoidCallback onClosed;

  const _GlassSelectOverlay({
    super.key,
    required this.triggerRect,
    required this.value,
    required this.options,
    required this.labelOf,
    required this.onChanged,
    required this.onTriggerSag,
    required this.onRequestClose,
    required this.onClosed,
  });

  @override
  State<_GlassSelectOverlay<T>> createState() => _GlassSelectOverlayState<T>();
}

class _GlassSelectOverlayState<T> extends State<_GlassSelectOverlay<T>>
    with SingleTickerProviderStateMixin {
  // Exact constants from `engine.ts` (`GOOEY` × `QUICK.stretch`):
  //   openSpeed  = 11 * 2.12 = 23.32, damping = 1.0  (in place within 2% by 250ms)
  //   closeSpeed = 26 * 1.12 = 29.12, damping = 1.0  (gone by 200ms)
  static const _openSpring = GlassSpringParams(omega: 23.32, zeta: 1.0);
  static const _closeSpring = GlassSpringParams(omega: 29.12, zeta: 1.0);
  static const _attachSpring = GlassSpringParams(omega: 36.0, zeta: 1.0);
  static const _snapSpring = GlassSpringParams(omega: 14.0, zeta: 1.0);

  static const double _sideOffset = 12.0; // sideOffset={12} in glass-select.tsx
  static const double _panelPadding = 6.0; // p-1.5
  static const double _itemHeight = 40.0; // h-10
  static const double _maxListHeight = 288.0; // max-h-72
  static const double _panelRadius = 24.0; // rounded-3xl
  static const double _nearEdgeAt = 0.30; // NEAR_EDGE in glass-popup.tsx
  static const double _neckPull = 11.0; // GOOEY.neckPull
  static const double _triggerSag = 5.0; // GOOEY.triggerSag
  static const double _listOutSeconds = 0.065; // LIST_OUT in glass-popup.tsx
  static const double _itemsGap = 0.026; // QUICK-scaled stagger gap
  static const double _itemsFade = 0.105; // QUICK-scaled item fade

  late final Ticker _ticker;
  Duration? _lastTick;

  final GlassSpring _open = GlassSpring(0.0);
  final GlassSpring _bridge = GlassSpring(0.0);

  bool _closing = false;
  bool _detached = false;
  double _reveal = 0.0;
  double _listOut = 1.0;
  T? _hoveredOption;
  T? _pressedOption;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void startClosing() {
    if (_closing) return;
    _closing = true;
    _lastTick = null;
    if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  void _choose(T option) {
    if (_closing) return;
    setState(() => _pressedOption = option);
    widget.onChanged(option);
    startClosing();
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == null
        ? 1.0 / 60.0
        : ((elapsed - _lastTick!).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _lastTick = elapsed;

    final reduced = mounted && MediaQuery.disableAnimationsOf(context);
    if (reduced) {
      if (_closing) {
        _open.snap(0.0);
        _bridge.snap(0.0);
        _ticker.stop();
        widget.onTriggerSag(0.0);
        widget.onClosed();
        return;
      } else {
        _open.snap(1.0);
        _bridge.snap(0.0);
        _reveal = 99.0;
        _listOut = 1.0;
        _ticker.stop();
        widget.onTriggerSag(0.0);
        if (mounted) setState(() {});
        return;
      }
    }

    var moving = false;

    if (!_closing) {
      if (_open.step(1.0, _openSpring, dt)) moving = true;
      if (!_detached && _open.x >= 0.14) {
        _detached = true;
      }
      final bridgeTarget = _detached ? 0.0 : 1.0;
      if (_bridge.step(
        bridgeTarget,
        _detached ? _snapSpring : _attachSpring,
        dt,
      )) {
        moving = true;
      }
      _listOut = 1.0;
      if (_open.x > 0.45) {
        final maxReveal = widget.options.length * _itemsGap + _itemsFade + 0.05;
        if (_reveal < maxReveal) {
          _reveal = math.min(_reveal + dt, maxReveal);
          moving = true;
        }
      }
    } else {
      // Closing replays quickly (~200ms); items fade ahead of the glass.
      _listOut = math.max(0.0, _listOut - dt / _listOutSeconds);
      if (_listOut > 0) moving = true;
      if (_open.step(0.0, _closeSpring, dt)) moving = true;
      final reattach = _open.x > 0.08 && _open.x < 0.48;
      if (_bridge.step(
        reattach ? 0.65 : 0.0,
        reattach ? _attachSpring : _snapSpring,
        dt,
      )) {
        moving = true;
      }
      if (_open.x <= 0.015 && _open.v.abs() < 0.25) {
        _open.snap(0.0);
        _bridge.snap(0.0);
        _ticker.stop();
        widget.onTriggerSag(0.0);
        widget.onClosed();
        return;
      }
    }

    final dir = _opensDown(context) ? 1.0 : -1.0;
    final hold = _bridge.x.clamp(0.0, 1.0) *
        glassSmoothstep(0.0, 0.55, _open.x.clamp(0.0, 1.0));
    widget.onTriggerSag(dir * _triggerSag * hold);

    if (!moving && _ticker.isActive) {
      _ticker.stop();
      _lastTick = null;
    }
    if (mounted) setState(() {});
  }

  double _listHeight() {
    final raw = widget.options.length * _itemHeight;
    return math.min(raw, _maxListHeight);
  }

  double _panelHeight() => _listHeight() + _panelPadding * 2;

  bool _opensDown(BuildContext context) {
    final screenH = MediaQuery.sizeOf(context).height;
    final spaceBelow = screenH - widget.triggerRect.bottom - _sideOffset - 12;
    return spaceBelow >= _panelHeight() || spaceBelow >= widget.triggerRect.top;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final fg = isDark ? Colors.white : const Color(0xFF171717);
    final screenSize = MediaQuery.sizeOf(context);
    final openDown = _opensDown(context);
    final dir = openDown ? 1.0 : -1.0;

    final fullWidth = widget.triggerRect.width;
    final fullHeight = _panelHeight();
    final fullLeft = widget.triggerRect.left.clamp(
      8.0,
      math.max(8.0, screenSize.width - fullWidth - 8.0),
    );
    final fullTop = openDown
        ? widget.triggerRect.bottom + _sideOffset
        : widget.triggerRect.top - _sideOffset - fullHeight;
    final fullBottom = fullTop + fullHeight;

    final y = _open.x.clamp(0.0, 1.06);
    final t = y.clamp(0.0, 1.0);
    final b = _bridge.x.clamp(0.0, 1.0);

    // Exact gooey stretch geometry from `glass-popup.tsx` lines 587-613:
    final triggerEdge = openDown
        ? widget.triggerRect.bottom
        : widget.triggerRect.top;
    final panelNear = openDown ? fullTop : fullBottom;
    final panelFar = openDown ? fullBottom : fullTop;

    final near = glassLerp(
      triggerEdge - dir * 4.0,
      panelNear - dir * _neckPull * b,
      glassSmoothstep(0.0, _nearEdgeAt, t),
    );
    final far = glassLerp(triggerEdge - dir * 1.0, panelFar, y);

    final curTop = math.min(near, far);
    final curBottom = math.max(near, far);
    final curHeight = math.max(curBottom - curTop, 2.0);
    final curWidth = math.max(glassLerp(fullWidth * 0.64, fullWidth, t), 16.0);
    final curLeft = fullLeft + (fullWidth - curWidth) * 0.5;
    final curRadius = math.min(
      glassLerp(_panelRadius, _panelRadius * 1.35, b),
      math.min(curWidth * 0.5, curHeight * 0.5),
    );

    final outFactor = glassSmoothstep(0.0, 44.0, (far - triggerEdge).abs());
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.22)
        : Colors.black.withValues(alpha: 0.085);
    final glassFill = isDark
        ? const Color(0xFF14181F).withValues(alpha: 0.78)
        : Colors.white.withValues(alpha: 0.78);

    return Stack(
      children: [
        // Dismiss barrier
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onRequestClose,
          ),
        ),
        // Liquid glass gooey neck bridge connecting trigger and popup while
        // the neck is still attached (`b > 0.02`).
        if (b > 0.02 && t > 0.02)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _GooeyNeckPainter(
                  triggerRect: widget.triggerRect,
                  panelRect: Rect.fromLTWH(
                    curLeft,
                    curTop,
                    curWidth,
                    curHeight,
                  ),
                  openDown: openDown,
                  bridge: b * glassSmoothstep(0.0, 0.25, t),
                  fillColor: glassFill,
                  borderColor: borderColor,
                ),
              ),
            ),
          ),
        // The emerging frosted glass popup card.
        Positioned(
          left: curLeft,
          top: curTop,
          width: curWidth,
          height: curHeight,
          child: IgnorePointer(
            ignoring: _closing,
            child: Material(
              color: Colors.transparent,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(curRadius),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: (isDark ? 0.34 : 0.105) * outFactor,
                      ),
                      blurRadius: isDark ? 52 : 44,
                      offset: const Offset(0, 18),
                    ),
                    if (!isDark)
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.045 * outFactor),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(curRadius),
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(
                      sigmaX: 16.0 * t,
                      sigmaY: 16.0 * t,
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        color: glassFill,
                        borderRadius: BorderRadius.circular(curRadius),
                        border: Border.all(color: borderColor, width: 0.8),
                      ),
                      child: Opacity(
                        opacity: (_listOut * glassSmoothstep(0.25, 0.72, t))
                            .clamp(0.0, 1.0),
                        child: OverflowBox(
                          alignment: openDown
                              ? Alignment.topCenter
                              : Alignment.bottomCenter,
                          minWidth: fullWidth,
                          maxWidth: fullWidth,
                          minHeight: fullHeight,
                          maxHeight: fullHeight,
                          child: Padding(
                            padding: const EdgeInsets.all(_panelPadding),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(18),
                              child: ListView.builder(
                                padding: EdgeInsets.zero,
                                itemExtent: _itemHeight,
                                itemCount: widget.options.length,
                                itemBuilder: (context, index) {
                                  final option = widget.options[index];
                                  final isSelected = option == widget.value;
                                  final isHighlighted =
                                      option == _hoveredOption ||
                                      option == _pressedOption ||
                                      isSelected;
                                  final itemIn =
                                      ((_reveal - index * _itemsGap) /
                                              _itemsFade)
                                          .clamp(0.0, 1.0);
                                  final itemSlideY = (1.0 - itemIn) * 6.0;

                                  return Opacity(
                                    opacity: itemIn,
                                    child: Transform.translate(
                                      offset: Offset(0, itemSlideY),
                                      child: MouseRegion(
                                        cursor: SystemMouseCursors.click,
                                        onEnter: (_) => setState(
                                          () => _hoveredOption = option,
                                        ),
                                        onExit: (_) {
                                          if (_hoveredOption == option) {
                                            setState(
                                              () => _hoveredOption = null,
                                            );
                                          }
                                        },
                                        child: GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTapDown: (_) => setState(
                                            () => _pressedOption = option,
                                          ),
                                          onTapCancel: () {
                                            if (_pressedOption == option) {
                                              setState(
                                                () => _pressedOption = null,
                                              );
                                            }
                                          },
                                          onTap: () => _choose(option),
                                          child: AnimatedContainer(
                                            duration: const Duration(
                                              milliseconds: 110,
                                            ),
                                            curve: Curves.easeOut,
                                            height: _itemHeight,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                            ),
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(16),
                                              color: isHighlighted
                                                  ? (isDark
                                                        ? Colors.white
                                                              .withValues(
                                                                alpha: 0.12,
                                                              )
                                                        : Colors.black
                                                              .withValues(
                                                                alpha: 0.08,
                                                              ))
                                                  : Colors.transparent,
                                            ),
                                            alignment: Alignment.centerLeft,
                                            child: Text(
                                              widget.labelOf(option) ?? '',
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 15,
                                                fontWeight: isSelected
                                                    ? FontWeight.w600
                                                    : FontWeight.w500,
                                                color: fg,
                                                letterSpacing: -0.1,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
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

/// Draws the thinning liquid-glass neck bridging the trigger and popup during
/// the first moments of the gooey emergence before surface tension snaps.
class _GooeyNeckPainter extends CustomPainter {
  final Rect triggerRect;
  final Rect panelRect;
  final bool openDown;
  final double bridge;
  final Color fillColor;
  final Color borderColor;

  const _GooeyNeckPainter({
    required this.triggerRect,
    required this.panelRect,
    required this.openDown,
    required this.bridge,
    required this.fillColor,
    required this.borderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final y0 = openDown ? triggerRect.bottom - 2.0 : triggerRect.top + 2.0;
    final y1 = openDown ? panelRect.top + 2.0 : panelRect.bottom - 2.0;
    if ((y1 - y0).abs() < 1.0) return;

    final cx = triggerRect.center.dx;
    final halfWide = triggerRect.width * glassLerp(0.10, 0.30, bridge);
    final halfWaist = halfWide * glassLerp(0.18, 0.62, bridge);
    final midY = (y0 + y1) * 0.5;

    final path = Path()
      ..moveTo(cx - halfWide, y0)
      ..quadraticBezierTo(cx - halfWaist, midY, cx - halfWide, y1)
      ..lineTo(cx + halfWide, y1)
      ..quadraticBezierTo(cx + halfWaist, midY, cx + halfWide, y0)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..color = fillColor.withValues(alpha: fillColor.a * bridge * 0.92)
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(covariant _GooeyNeckPainter oldDelegate) =>
      oldDelegate.bridge != bridge ||
      oldDelegate.panelRect != panelRect ||
      oldDelegate.triggerRect != triggerRect;
}
