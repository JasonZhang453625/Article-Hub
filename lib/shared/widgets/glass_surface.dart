import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'glass_backdrop.dart';

enum GlassTone { clear, tinted, selected, accent }

enum GlassEffect { flat, liquid }

/// Paints the material independently of the control's focus and semantics.
class GlassSurface extends StatelessWidget {
  static const capsule = BorderRadius.all(Radius.circular(999));

  final Widget child;
  final GlassTone tone;
  final GlassEffect effect;
  final BorderRadius borderRadius;

  const GlassSurface({
    super.key,
    required this.child,
    this.tone = GlassTone.tinted,
    this.effect = GlassEffect.flat,
    this.borderRadius = capsule,
  }) : assert(effect != GlassEffect.liquid || borderRadius == capsule);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final base = switch (tone) {
      GlassTone.clear =>
        dark ? const Color(0xFF273C4D) : const Color(0xFFEAF6FD),
      GlassTone.tinted =>
        dark ? const Color(0xFF213644) : const Color(0xFFE4F2FB),
      GlassTone.selected =>
        dark ? const Color(0xFF28506B) : const Color(0xFFCBEAFB),
      GlassTone.accent =>
        dark ? const Color(0xFF94E3FF) : const Color(0xFF07527B),
    };
    final liquid = effect == GlassEffect.liquid && !highContrast;
    final rim = dark ? const Color(0xFFB8E7FC) : Colors.white;
    final shadow = dark ? Colors.black : const Color(0xFF143C58);

    Widget material(bool refracting) {
      final opacity = switch ((tone, liquid, refracting)) {
        (_, false, _) => 1.0,
        (GlassTone.clear, true, true) => dark ? 0.20 : 0.27,
        (GlassTone.clear, true, false) => 0.80,
        (_, true, true) => 0.83,
        (_, true, false) => 0.90,
      };
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: highContrast
              ? null
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  stops: const [0, 0.32, 1],
                  colors: [
                    Color.lerp(
                      base,
                      rim,
                      tone == GlassTone.accent ? 0.20 : 0.42,
                    )!.withValues(alpha: opacity),
                    base.withValues(alpha: opacity),
                    Color.lerp(base, shadow, 0.08)!.withValues(alpha: opacity),
                  ],
                ),
          color: highContrast ? base : null,
          borderRadius: borderRadius,
        ),
        position: DecorationPosition.background,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.fromBorderSide(
              BorderSide(
                color: highContrast
                    ? theme.colorScheme.onSurface
                    : rim.withValues(alpha: dark ? 0.34 : 0.90),
              ),
            ),
            borderRadius: borderRadius,
            gradient: highContrast
                ? null
                : LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0, 0.065, 0.18, 0.82, 1],
                    colors: [
                      rim.withValues(alpha: dark ? 0.34 : 0.62),
                      rim.withValues(alpha: 0.12),
                      Colors.transparent,
                      Colors.transparent,
                      shadow.withValues(alpha: dark ? 0.28 : 0.12),
                    ],
                  ),
          ),
          child: child,
        ),
      );
    }

    if (!liquid) return material(false);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: shadow.withValues(alpha: dark ? 0.36 : 0.18),
            blurRadius: 18,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: kIsWeb
            ? WebGlassBackdrop(
                builder: material,
                bend: tone == GlassTone.clear ? 24 : 15,
              )
            : _GlassBackdrop(builder: material),
      ),
    );
  }
}

class _GlassBackdrop extends StatefulWidget {
  final Widget Function(bool refracting) builder;

  const _GlassBackdrop({required this.builder});

  @override
  State<_GlassBackdrop> createState() => _GlassBackdropState();
}

class _GlassBackdropState extends State<_GlassBackdrop> {
  static Future<ui.FragmentProgram?>? _program;
  static final _blur = ui.ImageFilter.blur(sigmaX: 7, sigmaY: 7);
  ui.FragmentShader? _shader;
  ui.ImageFilter? _refraction;

  @override
  void initState() {
    super.initState();
    if (ui.ImageFilter.isShaderFilterSupported) _loadRefraction();
  }

  static Future<ui.FragmentProgram?> _loadProgram() async {
    try {
      return await ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
    } catch (error) {
      debugPrint('Liquid glass shader unavailable: $error');
      return null;
    }
  }

  Future<void> _loadRefraction() async {
    final program = await (_program ??= _loadProgram());
    if (!mounted || program == null) return;
    final shader = program.fragmentShader()..setFloat(2, 0.38);
    setState(() {
      _shader = shader;
      _refraction = ui.ImageFilter.shader(shader);
    });
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BackdropFilter(
    filter: _refraction ?? _blur,
    child: widget.builder(_refraction != null),
  );
}

/// A Material action on a glass surface. Its touch target stays fixed on press.
class GlassButton extends StatefulWidget {
  final Widget child;
  final VoidCallback? onPressed;
  final String? tooltip;
  final GlassTone tone;
  final GlassEffect effect;
  final bool iconOnly;

  const GlassButton({
    super.key,
    required this.child,
    required this.onPressed,
    this.tooltip,
    this.tone = GlassTone.tinted,
    this.effect = GlassEffect.flat,
    this.iconOnly = false,
  });

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton> {
  int? _pointer;
  Offset _anchor = Offset.zero;
  Offset _pull = Offset.zero;
  bool _hovered = false;

  void _press(PointerDownEvent event) {
    if (_pointer != null) return;
    setState(() {
      _pointer = event.pointer;
      _anchor = event.position;
    });
  }

  void _drag(PointerMoveEvent event) {
    if (_pointer != event.pointer) return;
    final delta = event.position - _anchor;
    setState(() => _pull = delta / (3 + delta.distance / 16));
  }

  void _release(PointerEvent event) {
    if (_pointer != event.pointer) return;
    setState(() {
      _pointer = null;
      _pull = Offset.zero;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = widget.onPressed != null;
    final foreground = widget.tone == GlassTone.accent
        ? (scheme.brightness == Brightness.dark
              ? const Color(0xFF10273F)
              : Colors.white)
        : scheme.onSurface;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final large = widget.effect == GlassEffect.liquid;
    final size = large ? 54.0 : 48.0;
    final animated = large && enabled && !reduceMotion;
    final held = animated && _pointer != null;
    Widget button = Stack(
      clipBehavior: Clip.none,
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: TweenAnimationBuilder<Offset>(
              tween: Tween(end: animated ? _pull : Offset.zero),
              duration: !animated || held
                  ? Duration.zero
                  : const Duration(milliseconds: 430),
              curve: Curves.elasticOut,
              builder: (context, pull, child) {
                final stretch = (pull.distance / 65).clamp(0.0, 0.22);
                final angle = pull == Offset.zero ? 0.0 : pull.direction;
                return Transform.translate(
                  offset: pull,
                  child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.rotationZ(angle)
                      ..multiply(
                        Matrix4.diagonal3Values(
                          1 + stretch,
                          1 - stretch * 0.42,
                          1,
                        ),
                      )
                      ..rotateZ(-angle),
                    child: AnimatedScale(
                      scale: held
                          ? 1.12
                          : animated && _hovered
                          ? 1.065
                          : 1,
                      duration: animated
                          ? const Duration(milliseconds: 260)
                          : Duration.zero,
                      curve: held ? Curves.easeOutCubic : Curves.easeOutBack,
                      child: child,
                    ),
                  ),
                );
              },
              child: GlassSurface(
                tone: enabled ? widget.tone : GlassTone.tinted,
                effect: widget.effect,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
        TextButton(
          onPressed: widget.onPressed,
          style: ButtonStyle(
            minimumSize: WidgetStatePropertyAll(Size(size, size)),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: WidgetStatePropertyAll(
              widget.iconOnly
                  ? EdgeInsets.zero
                  : const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            ),
            shape: const WidgetStatePropertyAll(StadiumBorder()),
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.disabled)
                  ? scheme.onSurface.withValues(alpha: 0.58)
                  : foreground,
            ),
            overlayColor: WidgetStateProperty.resolveWith(
              (states) =>
                  states.contains(WidgetState.pressed) ||
                      states.contains(WidgetState.focused)
                  ? foreground.withValues(alpha: 0.16)
                  : states.contains(WidgetState.hovered)
                  ? foreground.withValues(alpha: 0.08)
                  : null,
            ),
            side: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.focused)
                  ? BorderSide(color: foreground, width: 2)
                  : BorderSide.none,
            ),
          ),
          child: Transform.translate(
            offset: animated ? _pull * 0.45 : Offset.zero,
            transformHitTests: false,
            child: widget.child,
          ),
        ),
      ],
    );
    if (widget.iconOnly) button = SizedBox(width: size, child: button);
    if (animated) {
      button = MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Listener(
          onPointerDown: _press,
          onPointerMove: _drag,
          onPointerUp: _release,
          onPointerCancel: _release,
          child: button,
        ),
      );
    }
    final tooltip = widget.tooltip;
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }
}
