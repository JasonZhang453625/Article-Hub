import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'glass_physics.dart';
import 'glass_surface.dart';

/// Frosted Liquid Glass search input faithful to `GlassInput` / `GlassSearch` in
/// liquidglass.onemorethink.dev:
/// - Empty: a single continuous frosted glass pill
/// - Typed: a circular clear-button droplet pinches off the right end through a
///   real shader smooth-union metaball bridge (`SPRINGS.dropletOut`)
/// - Cleared: tapping the droplet clears the query, keeps focus, and melts the
///   droplet smoothly back into the search pill (`SPRINGS.dropletIn`).
class GlassSearchField extends StatefulWidget {
  const GlassSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.clearLabel,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String hint;
  final String clearLabel;
  final ValueChanged<String> onChanged;

  @override
  State<GlassSearchField> createState() => _GlassSearchFieldState();
}

class _GlassSearchFieldState extends State<GlassSearchField>
    with SingleTickerProviderStateMixin {
  static const double _height = 48.0;
  static const double _dropletGap = 10.0;
  static const double _apartPull = _height + _dropletGap;

  final FocusNode _focus = FocusNode();
  late final Ticker _ticker;
  Duration? _lastTick;

  final GlassSpring _drop = GlassSpring(0.0);
  final GlassPressLightState _light = GlassPressLightState();
  bool _hasText = false;
  bool _focused = false;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _hasText = widget.controller.text.isNotEmpty;
    _drop.snap(_hasText ? 1.0 : 0.0);
    _ticker = createTicker(_onTick);
    widget.controller.addListener(_handleTextChanged);
    _focus.addListener(_handleFocusChanged);
  }

  @override
  void didUpdateWidget(GlassSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handleTextChanged);
      widget.controller.addListener(_handleTextChanged);
      _handleTextChanged();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleTextChanged);
    _focus.removeListener(_handleFocusChanged);
    _ticker.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _handleFocusChanged() {
    if (_focused == _focus.hasFocus) return;
    setState(() => _focused = _focus.hasFocus);
  }

  void _handleTextChanged() {
    final next = widget.controller.text.isNotEmpty;
    if (next == _hasText) return;
    _hasText = next;
    _closing = !next;
    final reduced = mounted && MediaQuery.disableAnimationsOf(context);
    if (reduced) {
      _drop.snap(next ? 1.0 : 0.0);
      setState(() {});
    } else {
      _wake();
      setState(() {});
    }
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

    final reduced = mounted && MediaQuery.disableAnimationsOf(context);
    var moving = false;
    if (reduced) {
      _drop.snap(_hasText ? 1.0 : 0.0);
      _light.reset();
    } else {
      final params = _hasText
          ? GlassSprings.dropletOut
          : GlassSprings.dropletIn;
      if (_drop.step(_hasText ? 1.0 : 0.0, params, dt)) moving = true;
      if (_light.step(dt, reducedMotion: false)) moving = true;
    }

    if (!moving && _ticker.isActive) {
      _ticker.stop();
      _lastTick = null;
    }
    if (mounted) setState(() {});
  }

  void _clear() {
    if (widget.controller.text.isEmpty) return;
    widget.controller.clear();
    widget.onChanged('');
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final fg = dark ? const Color(0xFFF5F5F7) : const Color(0xFF1D1D1F);
    final muted = fg.withValues(alpha: 0.54);
    final rtl = Directionality.of(context) == TextDirection.rtl;

    return SizedBox(
      height: _height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 280.0;
          final t = _drop.x.clamp(0.0, 1.06);
          final pull = math.min(_apartPull * t, math.max(0.0, width - 110.0));
          final radius = _height * 0.5;
          final showDroplet = t > 0.002 && width > 140.0;

          // Smooth-union metaball bridge matching `glass-layer.tsx` (lines 905-945).
          final rawBridge =
              _height *
              0.34 *
              glassSmoothstep(0.0, 0.15, t) *
              (1.0 - glassSmoothstep(0.78, 1.0, t));
          final dip =
              math.sqrt(radius * radius + (pull * 0.5) * (pull * 0.5)) - radius;
          final bridge = _closing
              ? math.min(rawBridge, math.max(0.0, 4.0 * dip))
              : rawBridge;

          final dirSign = rtl ? -1.0 : 1.0;
          final droplet = showDroplet
              ? GlassDropletSpec(
                  offset: Offset(
                    dirSign * (width * 0.5 - radius + pull * 0.5),
                    0.0,
                  ),
                  radius: radius,
                  bridge: bridge,
                )
              : null;

          // Clear icon comes into focus once the droplet begins separating.
          final iconFocus = ((t - 0.35) / 0.55).clamp(0.0, 1.0);
          final iconScale = glassLerp(0.45, 1.0, iconFocus);

          final optics = GlassOptics.input(
            dark: dark,
            shadowOffset: 7.0,
            shadowSoftness: 24.0,
          );

          return Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (event) {
              if (MediaQuery.disableAnimationsOf(context)) return;
              final localFromCenter =
                  event.localPosition - Offset(width * 0.5, _height * 0.5);
              _light.pressDown(
                localFromCenter,
                Size(width, _height),
                isButton: false,
              );
              _wake();
            },
            onPointerUp: (_) {
              _light.release();
              if (!MediaQuery.disableAnimationsOf(context)) _wake();
            },
            onPointerCancel: (_) {
              _light.release();
              if (!MediaQuery.disableAnimationsOf(context)) _wake();
            },
            child: GlassSurface(
              material: GlassMaterial.clear,
              optics: optics,
              tintColor: dark ? const Color(0xFF1F2730) : Colors.white,
              borderRadius: radius,
              restHeight: _height,
              growX: -pull * 0.5,
              bodyShift: Offset(-dirSign * pull * 0.5, 0.0),
              droplet: droplet,
              lightCenter: _light.lightLocal,
              lightRadius: _light.lightRadius,
              lightStrength: _light.lightStrength,
              canvasOverflow: const EdgeInsets.fromLTRB(12, 8, 12, 14),
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(end: pull),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(radius),
                          border: _focused
                              ? Border.all(
                                  color: const Color(
                                    0xFF3291FF,
                                  ).withValues(alpha: 0.7),
                                  width: 1.5,
                                )
                              : null,
                        ),
                        child: Row(
                          children: [
                            const SizedBox(width: 14),
                            Icon(
                              Icons.search_rounded,
                              size: 20,
                              color: muted,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: widget.controller,
                                focusNode: _focus,
                                onChanged: widget.onChanged,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                  color: fg,
                                ),
                                decoration: InputDecoration(
                                  hintText: widget.hint,
                                  hintStyle: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w400,
                                    color: muted,
                                  ),
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  filled: false,
                                  isCollapsed: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (_hasText || iconFocus > 0.01)
                    PositionedDirectional(
                      end: 0,
                      top: 0,
                      bottom: 0,
                      width: _height,
                      child: IgnorePointer(
                        ignoring: !_hasText,
                        child: _hasText
                            ? Tooltip(
                                message: widget.clearLabel,
                                child: Semantics(
                                  button: true,
                                  label: widget.clearLabel,
                                  child: GestureDetector(
                                    key: const ValueKey('clear-search'),
                                    behavior: HitTestBehavior.opaque,
                                    onTap: _clear,
                                    child: Center(
                                      child: Opacity(
                                        opacity: iconFocus,
                                        child: Transform.scale(
                                          scale: iconScale,
                                          child: Icon(
                                            Icons.close_rounded,
                                            size: 18,
                                            color: fg.withValues(alpha: 0.72),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            : Center(
                                child: Opacity(
                                  opacity: iconFocus,
                                  child: Transform.scale(
                                    scale: iconScale,
                                    child: Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                      color: fg.withValues(alpha: 0.72),
                                    ),
                                  ),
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
  }
}
