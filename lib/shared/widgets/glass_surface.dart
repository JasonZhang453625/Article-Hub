import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'glass_backdrop.dart';
import 'glass_physics.dart';

/// Glass material matching liquidglass.onemorethink.dev:
/// - [clear]: transparent/frosted glass that refracts what lies behind it.
/// - [tinted]: coloured glass that takes a semantic fill, thinning subtly at
///   the rim with full 3D bevel lighting, Fresnel, inner shading, and caustic.
enum GlassMaterial { clear, tinted }

/// Proportional button sizes matching liquidglass.onemorethink.dev (`sm`..`xl`).
enum GlassButtonSize { sm, md, lg, xl }

/// Shared shader program cache so GLSL compiles once per app session.
class GlassShaderPrograms {
  static Future<ui.FragmentProgram?>? _surfaceFuture;
  static Future<ui.FragmentProgram?>? _filterFuture;
  static ui.FragmentProgram? _surfaceProgram;
  static ui.FragmentProgram? _filterProgram;

  static ui.FragmentProgram? get surface => _surfaceProgram;
  static ui.FragmentProgram? get filter => _filterProgram;

  static Future<ui.FragmentProgram?> loadSurface() {
    if (_surfaceProgram != null) return Future.value(_surfaceProgram);
    return _surfaceFuture ??= _load(
      'shaders/liquid_glass_surface.frag',
      (p) => _surfaceProgram = p,
    );
  }

  static Future<ui.FragmentProgram?> loadFilter() {
    if (_filterProgram != null) return Future.value(_filterProgram);
    return _filterFuture ??= _load(
      'shaders/liquid_glass.frag',
      (p) => _filterProgram = p,
    );
  }

  static Future<ui.FragmentProgram?> _load(
    String asset,
    void Function(ui.FragmentProgram) assign,
  ) async {
    try {
      await GlassShaderTextures.ensureBlank();
      final program = await ui.FragmentProgram.fromAsset(asset);
      assign(program);
      return program;
    } catch (error) {
      debugPrint('Liquid glass shader ($asset) unavailable: $error');
      return null;
    }
  }
}

/// Optional circular droplet smoothly unioned (`melt`) with the main glass body.
class GlassDropletSpec {
  /// Center relative to the main body's center, in logical pixels.
  final Offset offset;

  /// Radius of the circular droplet, in logical pixels.
  final double radius;

  /// Smooth-union bridge softness `k`, in logical pixels.
  final double bridge;

  const GlassDropletSpec({
    required this.offset,
    required this.radius,
    required this.bridge,
  });
}

/// Optical parameters matching `GlassOptics` and `sliderOptics` in
/// liquidglass.onemorethink.dev (`engine.ts`, `glass-layer.tsx`, `glass-input.tsx`,
/// `glass-card.tsx`, `glass-lens.tsx`).
class GlassOptics {
  final double bevel;
  final double refract;
  final double dispersion;
  final double magnify;
  final double bendCurve;
  final double bendDepth;
  final double frostBlur;
  final double tintCover;
  final double edgeClear;
  final double saturation;
  final double rim;
  final double topRefl;
  final double inner;
  final double caustic;
  final double shadowOpacity;
  final double shadowSoftness;
  final double shadowOffset;
  final bool shadowFlush;
  final Color? outlineColor;
  final double outlineAlpha;
  final double outlineWidth;

  const GlassOptics({
    this.bevel = 52.0,
    this.refract = 40.0,
    this.dispersion = 0.12,
    this.magnify = 0.0,
    this.bendCurve = 1.6,
    this.bendDepth = 1.0,
    this.frostBlur = 0.0,
    this.tintCover = 0.24,
    this.edgeClear = 0.20,
    this.saturation = 1.15,
    this.rim = 0.55,
    this.topRefl = 0.30,
    this.inner = 0.10,
    this.caustic = 0.08,
    this.shadowOpacity = 0.12,
    this.shadowSoftness = 34.0,
    this.shadowOffset = 22.0,
    this.shadowFlush = false,
    this.outlineColor,
    this.outlineAlpha = 0.0,
    this.outlineWidth = 0.0,
  });

  /// Clear liquid glass button (`GlassButton` with `material: clear`).
  factory GlassOptics.clearButton({required bool dark, double press = 0.0}) {
    final pc = press.clamp(0.0, 1.0);
    return GlassOptics(
      bevel: glassLerp(50.4, 62.0, pc),
      refract: glassLerp(44.0, 37.0, pc),
      dispersion: 0.12,
      tintCover: dark ? 0.34 : 0.24,
      saturation: 1.25,
      rim: dark ? 0.58 : 0.55,
      topRefl: 0.30,
      inner: 0.10,
      caustic: 0.08,
      shadowOpacity: dark ? 0.24 : 0.12 * glassLerp(0.55, 1.0, pc),
      shadowSoftness: 34.0 * glassLerp(0.6, 1.0, pc),
      shadowOffset: 22.0 * glassLerp(0.5, 1.0, pc),
      outlineColor: dark ? Colors.white : Colors.black,
      outlineAlpha: dark ? 0.16 : 0.08,
      outlineWidth: 0.75,
    );
  }

  /// Tinted liquid glass button (`GlassButton` with `material: tinted`).
  factory GlassOptics.tintedButton({required bool dark, double press = 0.0}) {
    final pc = press.clamp(0.0, 1.0);
    return GlassOptics(
      bevel: glassLerp(50.4, 62.0, pc),
      refract: 0.0,
      dispersion: 0.0,
      tintCover: 1.0,
      edgeClear: 0.20,
      rim: dark ? 0.62 : 0.56,
      topRefl: 0.30,
      inner: 0.10,
      caustic: 0.08,
      shadowOpacity: dark ? 0.28 : 0.13 * glassLerp(0.55, 1.0, pc),
      shadowSoftness: 34.0 * glassLerp(0.6, 1.0, pc),
      shadowOffset: 22.0 * glassLerp(0.5, 1.0, pc),
    );
  }

  /// Frosted field glass (`OPTICS` in `glass-input.tsx` and `glass-search.tsx`).
  factory GlassOptics.input({required bool dark}) {
    return GlassOptics(
      bevel: 50.4,
      refract: 36.0,
      dispersion: 0.08,
      frostBlur: 3.5,
      tintCover: dark ? 0.68 : 0.74,
      saturation: 1.6,
      rim: dark ? 0.44 : 0.42,
      topRefl: 0.075,
      inner: 0.025,
      caustic: 0.02,
      shadowOpacity: dark ? 0.22 : 0.09,
      shadowSoftness: 44.0,
      shadowOffset: 16.0,
      shadowFlush: true,
      outlineColor: dark ? Colors.white : Colors.black,
      outlineAlpha: dark ? 0.18 : 0.13,
      outlineWidth: 0.85,
    );
  }

  /// Floating navigation dock glass (frosted refracting clear capsule).
  factory GlassOptics.dock({required bool dark}) {
    return GlassOptics(
      bevel: 50.4,
      refract: 38.0,
      dispersion: 0.10,
      frostBlur: 3.6,
      tintCover: dark ? 0.62 : 0.68,
      saturation: 1.5,
      rim: dark ? 0.48 : 0.52,
      topRefl: 0.12,
      inner: 0.04,
      caustic: 0.03,
      shadowOpacity: dark ? 0.28 : 0.13,
      shadowSoftness: 44.0,
      shadowOffset: 18.0,
      shadowFlush: true,
      outlineColor: dark ? Colors.white : Colors.black,
      outlineAlpha: dark ? 0.18 : 0.11,
      outlineWidth: 0.85,
    );
  }

  /// Frosted content card (`CARD_OPTICS` in `glass-card.tsx`).
  factory GlassOptics.card({required bool dark}) {
    return GlassOptics(
      bevel: 42.0,
      refract: 28.0,
      dispersion: 0.0,
      bendCurve: 2.8,
      bendDepth: 0.7,
      frostBlur: 3.0,
      tintCover: dark ? 0.62 : 0.85,
      saturation: 1.5,
      rim: dark ? 0.28 : 0.18,
      topRefl: 0.0,
      inner: 0.0,
      caustic: 0.0,
      shadowOpacity: dark ? 0.24 : 0.09,
      shadowSoftness: 48.0,
      shadowOffset: 18.0,
      shadowFlush: true,
      outlineColor: dark ? Colors.white : Colors.black,
      outlineAlpha: dark ? 0.28 : 0.08,
      outlineWidth: 0.95,
    );
  }

  /// Traveling segmented lens (`pressedLens` in `physics.ts` + `glass-lens.tsx`).
  /// Stays optically clear while gliding over labels so it refracts and
  /// magnifies them cleanly without turning into an opaque milky cover as the
  /// lens fades back into the resting pill underneath.
  factory GlassOptics.lens({required double press, required bool dark}) {
    final pc = press.clamp(0.0, 1.0);
    return GlassOptics(
      bevel: glassLerp(50.4, 62.0, pc),
      refract: glassLerp(14.0, 37.0, pc),
      dispersion: 0.12 * pc,
      magnify: 0.14 * pc,
      frostBlur: 0.0,
      tintCover: dark ? 0.14 : 0.08,
      saturation: glassLerp(1.05, 1.25, pc),
      rim: 0.58 * glassLerp(0.35, 1.0, pc),
      topRefl: 0.26 * pc,
      inner: 0.09 * pc,
      caustic: 0.08 * pc,
      shadowOpacity: (dark ? 0.24 : 0.12) * glassLerp(0.4, 1.0, pc),
      shadowSoftness: 34.0 * glassLerp(0.6, 1.0, pc),
      shadowOffset: 22.0 * glassLerp(0.5, 1.0, pc),
      outlineColor: dark ? Colors.white : Colors.black,
      outlineAlpha: dark ? 0.20 : 0.07,
      outlineWidth: 0.75,
    );
  }
}

/// Renders a single Liquid Glass surface behind [child] using our GLSL optical
/// shaders. Shadow, swell, and droplet overflow paint outside the widget's
/// layout box via `Stack(clipBehavior: Clip.none)` so layout metrics and hit
/// targets stay rock-steady.
class GlassSurface extends StatefulWidget {
  static const capsule = BorderRadius.all(Radius.circular(999));

  final Widget child;
  final GlassMaterial material;
  final GlassOptics? optics;
  final Color? tintColor;
  final Color? surfaceColor;
  final double borderRadius;

  /// Optional height used to normalize the 120-unit shading scale (e.g. a
  /// growing search field keeps the rim shading of its resting height).
  final double? restHeight;

  /// Geometric expansion/stretch of the glass SDF without distorting its corners.
  final double growX;
  final double growY;
  final double stretchX;
  final double stretchY;
  final Offset bodyShift;

  /// Optional gooey smooth-union droplet (e.g. search clear button).
  final GlassDropletSpec? droplet;

  /// Dynamic press GLOW & pointer LIGHT in local coordinates relative to center.
  final Offset glowCenter;
  final double glowRadius;
  final double glowAmount;
  final Offset lightCenter;
  final double lightRadius;
  final double lightStrength;

  /// Directional rim-light lean toward pointer/hover.
  final Offset lightDir;
  final double lightLean;

  /// When true, prefer the nearest [GlassBackdropScope] snapshot over
  /// `ImageFilter.shader` (used when refracting a sibling layer cleanly).
  final bool preferBackdropSnapshot;

  /// Extra padding around the painted shader canvas for shadow / swell / droplet.
  final EdgeInsets canvasOverflow;

  const GlassSurface({
    super.key,
    required this.child,
    this.material = GlassMaterial.clear,
    this.optics,
    this.tintColor,
    this.surfaceColor,
    this.borderRadius = 999.0,
    this.restHeight,
    this.growX = 0.0,
    this.growY = 0.0,
    this.stretchX = 1.0,
    this.stretchY = 1.0,
    this.bodyShift = Offset.zero,
    this.droplet,
    this.glowCenter = Offset.zero,
    this.glowRadius = 64.0,
    this.glowAmount = 0.0,
    this.lightCenter = Offset.zero,
    this.lightRadius = 72.0,
    this.lightStrength = 0.0,
    this.lightDir = const Offset(0.7, -0.7),
    this.lightLean = 0.0,
    this.preferBackdropSnapshot = false,
    this.canvasOverflow = const EdgeInsets.fromLTRB(18, 16, 18, 30),
  });

  @override
  State<GlassSurface> createState() => _GlassSurfaceState();
}

class _GlassSurfaceState extends State<GlassSurface> {
  final GlobalKey _paintKey = GlobalKey();
  ui.FragmentShader? _surfaceShader;
  ui.FragmentShader? _filterShader;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    final cachedSurface = GlassShaderPrograms.surface;
    final cachedFilter = GlassShaderPrograms.filter;
    if (cachedSurface != null && GlassShaderTextures.blank != null) {
      _surfaceShader = cachedSurface.fragmentShader();
      if (ui.ImageFilter.isShaderFilterSupported && cachedFilter != null) {
        _filterShader = cachedFilter.fragmentShader();
        return;
      }
      if (!ui.ImageFilter.isShaderFilterSupported) return;
    }
    _initShaders();
  }

  Future<void> _initShaders() async {
    if (_loading) return;
    _loading = true;
    await GlassShaderTextures.ensureBlank();
    final surfaceProg = await GlassShaderPrograms.loadSurface();
    ui.FragmentProgram? filterProg;
    if (ui.ImageFilter.isShaderFilterSupported) {
      filterProg = await GlassShaderPrograms.loadFilter();
    }
    if (!mounted) return;
    setState(() {
      _surfaceShader = surfaceProg?.fragmentShader();
      _filterShader = filterProg?.fragmentShader();
    });
  }

  @override
  void dispose() {
    _surfaceShader?.dispose();
    _filterShader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final optics = widget.optics ??
        (widget.material == GlassMaterial.tinted
            ? GlassOptics.tintedButton(dark: dark)
            : GlassOptics.clearButton(dark: dark));

    final surfaceColor = widget.surfaceColor ?? theme.scaffoldBackgroundColor;
    final Color tint = widget.tintColor ??
        (widget.material == GlassMaterial.tinted
            ? (dark ? const Color(0xFF2B3846) : Colors.white)
            : (dark ? const Color(0xFF1F2730) : Colors.white));

    if (highContrast) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: tint,
          borderRadius: BorderRadius.circular(widget.borderRadius),
          border: Border.all(color: theme.colorScheme.onSurface, width: 1.5),
        ),
        child: widget.child,
      );
    }

    final backdrop = GlassBackdropScope.maybeOf(context);
    final useLiveImpellerFilter = widget.material == GlassMaterial.clear &&
        !widget.preferBackdropSnapshot &&
        ui.ImageFilter.isShaderFilterSupported &&
        _filterShader != null;

    final overflow = widget.canvasOverflow;

    Widget buildLayer() {
      if (useLiveImpellerFilter) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final fullW = constraints.maxWidth;
            final fullH = constraints.maxHeight;
            final bodyW = math.max(2.0, fullW - overflow.horizontal);
            final bodyH = math.max(2.0, fullH - overflow.vertical);
            _configureFilterShader(
              shader: _filterShader!,
              fullSize: Size(fullW, fullH),
              bodySize: Size(bodyW, bodyH),
              overflow: overflow,
              optics: optics,
              tint: tint,
              surface: surfaceColor,
              dark: dark,
            );
            return ClipRect(
              child: BackdropFilter(
                filter: ui.ImageFilter.shader(_filterShader!),
                child: const SizedBox.expand(),
              ),
            );
          },
        );
      }

      if (_surfaceShader != null && GlassShaderTextures.blank != null) {
        Widget paintCanvas(ui.Image? sceneImage) {
          final hasScene =
              widget.material == GlassMaterial.clear && sceneImage != null;
          final mode = widget.material == GlassMaterial.tinted
              ? 0.0
              : (hasScene ? 1.0 : 2.0);
          final painter = _GlassSurfacePainter(
            shader: _surfaceShader!,
            backdrop: backdrop,
            sceneImage: sceneImage,
            paintKey: _paintKey,
            overflow: overflow,
            optics: optics,
            tint: tint,
            surface: surfaceColor,
            dark: dark,
            mode: mode,
            borderRadius: widget.borderRadius,
            restHeight: widget.restHeight,
            growX: widget.growX,
            growY: widget.growY,
            stretchX: widget.stretchX,
            stretchY: widget.stretchY,
            bodyShift: widget.bodyShift,
            droplet: widget.droplet,
            glowCenter: widget.glowCenter,
            glowRadius: widget.glowRadius,
            glowAmount: widget.glowAmount,
            lightCenter: widget.lightCenter,
            lightRadius: widget.lightRadius,
            lightStrength: widget.lightStrength,
            lightDir: widget.lightDir,
            lightLean: widget.lightLean,
          );

          final painted = CustomPaint(
            key: _paintKey,
            painter: painter,
            child: const SizedBox.expand(),
          );

          // In mode 2 (standalone clear glass with no scene snapshot and no
          // droplet), layer a real BackdropFilter blur underneath the optical
          // rim/glow/shadow shader.
          if (mode >= 1.5 && widget.droplet == null) {
            final blurSigma = math.max(optics.frostBlur * 2.2, 6.0);
            return Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  left: overflow.left,
                  top: overflow.top,
                  right: overflow.right,
                  bottom: overflow.bottom,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(widget.borderRadius),
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(
                        sigmaX: blurSigma,
                        sigmaY: blurSigma,
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
                painted,
              ],
            );
          }
          return painted;
        }

        if (widget.material == GlassMaterial.clear && backdrop != null) {
          return ListenableBuilder(
            listenable: backdrop,
            builder: (context, _) => paintCanvas(backdrop.image),
          );
        }
        return paintCanvas(null);
      }

      // Clean CSS-equivalent fallback before shaders load or in headless tests.
      return PositionedFallbackGlass(
        overflow: overflow,
        material: widget.material,
        optics: optics,
        tint: tint,
        borderRadius: widget.borderRadius,
        dark: dark,
      );
    }

    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.passthrough,
      children: [
        Positioned(
          left: -overflow.left,
          top: -overflow.top,
          right: -overflow.right,
          bottom: -overflow.bottom,
          child: IgnorePointer(child: buildLayer()),
        ),
        widget.child,
      ],
    );
  }

  void _configureFilterShader({
    required ui.FragmentShader shader,
    required Size fullSize,
    required Size bodySize,
    required EdgeInsets overflow,
    required GlassOptics optics,
    required Color tint,
    required Color surface,
    required bool dark,
  }) {
    final w = bodySize.width;
    final h = bodySize.height;
    final sh = math.max(1.0, widget.restHeight ?? h);
    final unit = sh / 120.0;
    final hx = math.max(1.0, (w * 0.5 + widget.growX) * widget.stretchX);
    final hy = math.max(1.0, (h * 0.5 + widget.growY) * widget.stretchY);
    final radius = widget.borderRadius >= math.min(hx, hy)
        ? math.min(hx, hy)
        : widget.borderRadius * (hy / math.max(h * 0.5, 1.0));
    final cx = overflow.left + w * 0.5 + widget.bodyShift.dx;
    final cy = overflow.top + h * 0.5 + widget.bodyShift.dy;
    final drop = widget.droplet;
    final outline = optics.outlineColor ?? (dark ? Colors.white : Colors.black);
    final lightStr = widget.lightStrength * (dark ? 0.16 : 0.30);

    // Note: floats 0, 1 are uSize (set automatically by Impeller).
    shader
      ..setFloat(2, fullSize.width)
      ..setFloat(3, fullSize.height)
      ..setFloat(4, cx)
      ..setFloat(5, cy)
      ..setFloat(6, hx)
      ..setFloat(7, hy)
      ..setFloat(8, radius)
      ..setFloat(9, unit)
      ..setFloat(10, drop?.offset.dx ?? 0.0)
      ..setFloat(11, drop?.offset.dy ?? 0.0)
      ..setFloat(12, drop?.radius ?? 0.0)
      ..setFloat(13, drop?.bridge ?? 0.0)
      ..setFloat(14, tint.r)
      ..setFloat(15, tint.g)
      ..setFloat(16, tint.b)
      ..setFloat(17, optics.tintCover)
      ..setFloat(18, surface.r)
      ..setFloat(19, surface.g)
      ..setFloat(20, surface.b)
      ..setFloat(21, 0.0)
      ..setFloat(22, optics.bevel)
      ..setFloat(23, optics.refract)
      ..setFloat(24, optics.dispersion)
      ..setFloat(25, optics.saturation)
      ..setFloat(26, optics.rim)
      ..setFloat(27, optics.topRefl)
      ..setFloat(28, optics.inner)
      ..setFloat(29, optics.caustic)
      ..setFloat(30, optics.shadowOpacity)
      ..setFloat(31, optics.shadowSoftness)
      ..setFloat(32, optics.shadowOffset)
      ..setFloat(33, optics.shadowFlush ? 1.0 : 0.0)
      ..setFloat(34, outline.r)
      ..setFloat(35, outline.g)
      ..setFloat(36, outline.b)
      ..setFloat(37, optics.outlineAlpha)
      ..setFloat(38, widget.glowCenter.dx / unit)
      ..setFloat(39, widget.glowCenter.dy / unit)
      ..setFloat(40, widget.glowRadius / unit)
      ..setFloat(41, widget.glowAmount)
      ..setFloat(42, widget.lightCenter.dx / unit)
      ..setFloat(43, widget.lightCenter.dy / unit)
      ..setFloat(44, widget.lightRadius / unit)
      ..setFloat(45, lightStr)
      ..setFloat(46, widget.lightDir.dx)
      ..setFloat(47, widget.lightDir.dy)
      ..setFloat(48, widget.lightLean)
      ..setFloat(49, optics.outlineWidth)
      ..setFloat(50, optics.magnify)
      ..setFloat(51, optics.bendCurve)
      ..setFloat(52, optics.frostBlur)
      ..setFloat(53, optics.bendDepth);
  }
}

class PositionedFallbackGlass extends StatelessWidget {
  final EdgeInsets overflow;
  final GlassMaterial material;
  final GlassOptics optics;
  final Color tint;
  final double borderRadius;
  final bool dark;

  const PositionedFallbackGlass({
    super.key,
    required this.overflow,
    required this.material,
    required this.optics,
    required this.tint,
    required this.borderRadius,
    required this.dark,
  });

  @override
  Widget build(BuildContext context) {
    final alpha = material == GlassMaterial.tinted
        ? 1.0
        : optics.tintCover.clamp(0.45, 0.92);
    final outline = optics.outlineColor ?? (dark ? Colors.white : Colors.black);
    return Padding(
      padding: overflow,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tint.withValues(alpha: alpha),
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(
            color: outline.withValues(
              alpha: math.max(optics.outlineAlpha, dark ? 0.16 : 0.10),
            ),
            width: math.max(optics.outlineWidth, 0.8),
          ),
          boxShadow: optics.shadowOpacity > 0.01
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: (optics.shadowOpacity * 0.75).clamp(0.0, 0.25),
                    ),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
      ),
    );
  }
}

class _GlassSurfacePainter extends CustomPainter {
  final ui.FragmentShader shader;
  final GlassBackdropController? backdrop;
  final ui.Image? sceneImage;
  final GlobalKey paintKey;
  final EdgeInsets overflow;
  final GlassOptics optics;
  final Color tint;
  final Color surface;
  final bool dark;
  final double mode;
  final double borderRadius;
  final double? restHeight;
  final double growX;
  final double growY;
  final double stretchX;
  final double stretchY;
  final Offset bodyShift;
  final GlassDropletSpec? droplet;
  final Offset glowCenter;
  final double glowRadius;
  final double glowAmount;
  final Offset lightCenter;
  final double lightRadius;
  final double lightStrength;
  final Offset lightDir;
  final double lightLean;

  const _GlassSurfacePainter({
    required this.shader,
    required this.backdrop,
    required this.sceneImage,
    required this.paintKey,
    required this.overflow,
    required this.optics,
    required this.tint,
    required this.surface,
    required this.dark,
    required this.mode,
    required this.borderRadius,
    required this.restHeight,
    required this.growX,
    required this.growY,
    required this.stretchX,
    required this.stretchY,
    required this.bodyShift,
    required this.droplet,
    required this.glowCenter,
    required this.glowRadius,
    required this.glowAmount,
    required this.lightCenter,
    required this.lightRadius,
    required this.lightStrength,
    required this.lightDir,
    required this.lightLean,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final bodyW = math.max(2.0, size.width - overflow.horizontal);
    final bodyH = math.max(2.0, size.height - overflow.vertical);
    final sh = math.max(1.0, restHeight ?? bodyH);
    final unit = sh / 120.0;
    final hx = math.max(1.0, (bodyW * 0.5 + growX) * stretchX);
    final hy = math.max(1.0, (bodyH * 0.5 + growY) * stretchY);
    final radius = borderRadius >= math.min(hx, hy)
        ? math.min(hx, hy)
        : borderRadius * (hy / math.max(bodyH * 0.5, 1.0));
    final cx = overflow.left + bodyW * 0.5 + bodyShift.dx;
    final cy = overflow.top + bodyH * 0.5 + bodyShift.dy;
    final drop = droplet;
    final outline = optics.outlineColor ?? (dark ? Colors.white : Colors.black);
    final lightStr = lightStrength * (dark ? 0.16 : 0.30);

    var effectiveMode = mode;
    var origin = Offset.zero;
    var sceneSize = const Size(1, 1);
    var xAxis = const Offset(1, 0);
    var yAxis = const Offset(0, 1);
    ui.Image samplerImage = GlassShaderTextures.blank!;

    if (mode >= 0.5 && mode < 1.5 && sceneImage != null && backdrop != null) {
      final source = backdrop!.boundaryKey.currentContext?.findRenderObject();
      final target = paintKey.currentContext?.findRenderObject();
      if (source is RenderBox &&
          target is RenderBox &&
          source.hasSize &&
          !source.size.isEmpty) {
        final o = source.globalToLocal(target.localToGlobal(Offset.zero));
        final ax =
            source.globalToLocal(target.localToGlobal(const Offset(1, 0))) - o;
        final ay =
            source.globalToLocal(target.localToGlobal(const Offset(0, 1))) - o;
        if (o.isFinite && ax.isFinite && ay.isFinite) {
          origin = o;
          sceneSize = source.size;
          xAxis = ax;
          yAxis = ay;
          samplerImage = sceneImage!;
        } else {
          effectiveMode = 2.0;
        }
      } else {
        effectiveMode = 2.0;
      }
    }

    final opticsW = effectiveMode < 0.5 ? optics.edgeClear : optics.saturation;

    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, cx)
      ..setFloat(3, cy)
      ..setFloat(4, hx)
      ..setFloat(5, hy)
      ..setFloat(6, radius)
      ..setFloat(7, unit)
      ..setFloat(8, drop?.offset.dx ?? 0.0)
      ..setFloat(9, drop?.offset.dy ?? 0.0)
      ..setFloat(10, drop?.radius ?? 0.0)
      ..setFloat(11, drop?.bridge ?? 0.0)
      ..setFloat(12, tint.r)
      ..setFloat(13, tint.g)
      ..setFloat(14, tint.b)
      ..setFloat(15, optics.tintCover)
      ..setFloat(16, surface.r)
      ..setFloat(17, surface.g)
      ..setFloat(18, surface.b)
      ..setFloat(19, effectiveMode)
      ..setFloat(20, optics.bevel)
      ..setFloat(21, optics.refract)
      ..setFloat(22, optics.dispersion)
      ..setFloat(23, opticsW)
      ..setFloat(24, optics.rim)
      ..setFloat(25, optics.topRefl)
      ..setFloat(26, optics.inner)
      ..setFloat(27, optics.caustic)
      ..setFloat(28, optics.shadowOpacity)
      ..setFloat(29, optics.shadowSoftness)
      ..setFloat(30, optics.shadowOffset)
      ..setFloat(31, optics.shadowFlush ? 1.0 : 0.0)
      ..setFloat(32, outline.r)
      ..setFloat(33, outline.g)
      ..setFloat(34, outline.b)
      ..setFloat(35, optics.outlineAlpha)
      ..setFloat(36, glowCenter.dx / unit)
      ..setFloat(37, glowCenter.dy / unit)
      ..setFloat(38, glowRadius / unit)
      ..setFloat(39, glowAmount)
      ..setFloat(40, lightCenter.dx / unit)
      ..setFloat(41, lightCenter.dy / unit)
      ..setFloat(42, lightRadius / unit)
      ..setFloat(43, lightStr)
      ..setFloat(44, lightDir.dx)
      ..setFloat(45, lightDir.dy)
      ..setFloat(46, lightLean)
      ..setFloat(47, optics.outlineWidth)
      ..setFloat(48, origin.dx)
      ..setFloat(49, origin.dy)
      ..setFloat(50, sceneSize.width)
      ..setFloat(51, sceneSize.height)
      ..setFloat(52, xAxis.dx)
      ..setFloat(53, xAxis.dy)
      ..setFloat(54, yAxis.dx)
      ..setFloat(55, yAxis.dy)
      ..setFloat(56, optics.magnify)
      ..setFloat(57, optics.bendCurve)
      ..setFloat(58, optics.frostBlur)
      ..setFloat(59, optics.bendDepth)
      ..setImageSampler(0, samplerImage);

    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_GlassSurfacePainter oldDelegate) => true;
}

/// Smooth blur-and-rise swap for changing icons or labels inside a glass
/// button (`GlassSwap` in `glass-layer.tsx`).
class GlassSwap extends StatelessWidget {
  final Widget child;
  final Duration duration;

  const GlassSwap({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 260),
  });

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (reducedMotion) return child;
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: const Cubic(0.23, 1.0, 0.32, 1.0),
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.14),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// Interactive Liquid Glass button faithfully matching `GlassButton` in
/// liquidglass.onemorethink.dev:
/// - Hover swells with out-of-phase wobbly springs (`hoverX`, `hoverY`)
/// - Press grows cleanly (`1.08x`), casts internal press GLOW & white LIGHT
///   right where the finger/pointer lands (zero Material grey tap flash)
/// - Holding and dragging pulls the glass through a rubber band, stretching
///   its SDF along the pull while keeping semicircular pill caps intact, then
///   springs back like gel on release
/// - Ticker runs strictly while moving or lit and stops completely at rest.
class GlassButton extends StatefulWidget {
  final Widget child;
  final VoidCallback? onPressed;
  final String? tooltip;
  final GlassMaterial material;
  final Color? tintColor;
  final Color? foregroundColor;
  final GlassButtonSize size;

  /// Explicit square diameter when [iconOnly] is true, or explicit height.
  final double? dimension;
  final bool iconOnly;
  final bool pull;
  final bool swell;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;

  const GlassButton({
    super.key,
    required this.child,
    required this.onPressed,
    this.tooltip,
    this.material = GlassMaterial.clear,
    this.tintColor,
    this.foregroundColor,
    this.size = GlassButtonSize.md,
    this.dimension,
    this.iconOnly = false,
    this.pull = true,
    this.swell = true,
    this.borderRadius = 999.0,
    this.padding,
  });

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton>
    with SingleTickerProviderStateMixin {
  static const _hoverScale = 1.04;
  static const _pressScale = 1.08;
  static const _hoverGrow = 0.08;
  static const _maxGrowPx = 6.0;
  static const _focusRingColor = Color(0xFF3291FF);

  late final Ticker _ticker;
  Duration? _lastTick;

  final GlassSpring _press = GlassSpring(0.0);
  final GlassSpring _hoverX = GlassSpring(0.0);
  final GlassSpring _hoverY = GlassSpring(0.0);
  final GlassSpring _scale = GlassSpring(1.0);
  final GlassPressLightState _light = GlassPressLightState();
  final GlassPullState _pull = GlassPullState();

  int? _activePointer;
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;
  Offset _lightDir = const Offset(0.7, -0.7);
  double _lightLean = 0.0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  bool get _enabled => widget.onPressed != null;

  double _heightForSize() {
    if (widget.dimension != null) return widget.dimension!;
    return switch (widget.size) {
      GlassButtonSize.sm => 36.0,
      GlassButtonSize.md => 42.0,
      GlassButtonSize.lg => 48.0,
      GlassButtonSize.xl => 56.0,
    };
  }

  EdgeInsetsGeometry _paddingForSize() {
    if (widget.padding != null) return widget.padding!;
    if (widget.iconOnly) return EdgeInsets.zero;
    return switch (widget.size) {
      GlassButtonSize.sm => const EdgeInsets.symmetric(horizontal: 14),
      GlassButtonSize.md => const EdgeInsets.symmetric(horizontal: 18),
      GlassButtonSize.lg => const EdgeInsets.symmetric(horizontal: 22),
      GlassButtonSize.xl => const EdgeInsets.symmetric(horizontal: 26),
    };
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

    final reducedMotion =
        mounted && MediaQuery.disableAnimationsOf(context);
    final box = context.findRenderObject();
    final width = box is RenderBox && box.hasSize ? box.size.width : 48.0;
    final maxScale = 1.0 + (2.0 * _maxGrowPx) / math.max(width, 1.0);

    final activeSwell = widget.swell && _enabled && !reducedMotion;
    final targetPress = activeSwell && _pressed ? 1.0 : 0.0;
    final targetHover = activeSwell && _hovered ? 1.0 : 0.0;
    final targetScale = activeSwell
        ? (_pressed
              ? math.min(_pressScale, maxScale)
              : _hovered
              ? math.min(_hoverScale, maxScale)
              : 1.0)
        : 1.0;

    var moving = false;
    if (reducedMotion) {
      _press.snap(0.0);
      _hoverX.snap(0.0);
      _hoverY.snap(0.0);
      _scale.snap(1.0);
      _light.reset();
      _pull.reset();
    } else {
      if (_press.step(targetPress, GlassSprings.press, dt)) moving = true;
      if (_hoverX.step(targetHover, GlassSprings.hoverX, dt)) moving = true;
      if (_hoverY.step(targetHover, GlassSprings.hoverY, dt)) moving = true;
      if (_scale.step(targetScale, GlassSprings.press, dt)) moving = true;
      if (_light.step(dt, reducedMotion: false)) moving = true;
      if (_pull.step(dt, reducedMotion: false)) moving = true;
    }

    if (!moving && _ticker.isActive) {
      _ticker.stop();
      _lastTick = null;
    }
    if (mounted) setState(() {});
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (!_enabled || _activePointer != null) return;
    final box = context.findRenderObject();
    final size = box is RenderBox && box.hasSize
        ? box.size
        : Size.square(_heightForSize());
    final localFromCenter =
        event.localPosition - Offset(size.width * 0.5, size.height * 0.5);

    _activePointer = event.pointer;
    _pressed = true;
    if (localFromCenter.distance > 1.0) {
      _lightDir = localFromCenter / localFromCenter.distance;
      _lightLean = 0.35;
    }

    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (!reducedMotion && widget.swell) {
      _light.pressDown(localFromCenter, size, isButton: true);
      if (widget.pull) {
        _pull.begin(event.position, size);
      }
      _wake();
    }
    setState(() {});
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (_activePointer != event.pointer) return;
    if (widget.pull && widget.swell && !MediaQuery.disableAnimationsOf(context)) {
      _pull.update(event.position);
      _wake();
    }
  }

  void _releasePointer() {
    _activePointer = null;
    _pressed = false;
    _light.release();
    _pull.end();
    if (mounted && !MediaQuery.disableAnimationsOf(context)) {
      _wake();
    } else if (mounted) {
      setState(() {});
    }
  }

  void _handlePointerUp(PointerUpEvent event) {
    if (_activePointer != event.pointer) return;
    _releasePointer();
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (_activePointer != event.pointer) return;
    _releasePointer();
  }

  void _handleTap() {
    if (!_enabled) return;
    widget.onPressed?.call();
  }

  void _handleHoverMove(PointerHoverEvent event) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final delta =
        event.localPosition - Offset(box.size.width * 0.5, box.size.height * 0.5);
    if (delta.distance > 1.0) {
      setState(() {
        _lightDir = delta / delta.distance;
        _lightLean = 0.36;
      });
    }
  }

  void _activateFromKeyboard() {
    if (!_enabled) return;
    final box = context.findRenderObject();
    final size = box is RenderBox && box.hasSize
        ? box.size
        : Size.square(_heightForSize());
    if (!MediaQuery.disableAnimationsOf(context) && widget.swell) {
      _light.pressDown(Offset.zero, size, isButton: true);
      _light.release();
      _wake();
    }
    widget.onPressed?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final height = _heightForSize();

    final Color effectiveTint = widget.tintColor ??
        (widget.material == GlassMaterial.tinted
            ? (dark ? const Color(0xFF3291FF) : const Color(0xFF10273F))
            : (dark ? const Color(0xFF222B34) : Colors.white));

    final Color effectiveFg = widget.foregroundColor ??
        (widget.material == GlassMaterial.tinted
            ? (effectiveTint.computeLuminance() > 0.52
                  ? const Color(0xFF1D1D1F)
                  : Colors.white)
            : (dark ? const Color(0xFFF5F5F7) : const Color(0xFF1D1D1F)));

    final optics = widget.material == GlassMaterial.tinted
        ? GlassOptics.tintedButton(dark: dark, press: _press.x)
        : GlassOptics.clearButton(dark: dark, press: _press.x);

    final growPx = height * _hoverGrow;
    final pullOffset = _pull.offset;
    final scaleVal = _scale.x.clamp(0.85, 1.15);

    Widget content = Padding(
      padding: _paddingForSize(),
      child: Center(
        widthFactor: widget.iconOnly ? null : 1.0,
        child: IconTheme.merge(
          data: IconThemeData(color: effectiveFg, size: widget.size == GlassButtonSize.sm ? 18 : 20),
          child: DefaultTextStyle.merge(
            style: TextStyle(
              color: effectiveFg,
              fontWeight: FontWeight.w600,
              fontSize: switch (widget.size) {
                GlassButtonSize.sm => 13,
                GlassButtonSize.md => 14,
                GlassButtonSize.lg => 15,
                GlassButtonSize.xl => 16,
              },
              letterSpacing: -0.1,
            ),
            child: widget.child,
          ),
        ),
      ),
    );

    if (pullOffset != Offset.zero || (scaleVal - 1.0).abs() > 0.001) {
      content = Transform.translate(
        offset: pullOffset,
        transformHitTests: false,
        child: Transform.scale(
          scale: scaleVal,
          transformHitTests: false,
          child: content,
        ),
      );
    }

    Widget surface = GlassSurface(
      material: widget.material,
      optics: optics,
      tintColor: effectiveTint,
      borderRadius: widget.borderRadius,
      restHeight: height,
      growX: growPx * _hoverX.x + (scaleVal - 1.0) * height * 0.5,
      growY: growPx * _hoverY.x + (scaleVal - 1.0) * height * 0.5,
      stretchX: _pull.stretchX,
      stretchY: _pull.stretchY,
      bodyShift: pullOffset,
      glowCenter: _light.glowLocal,
      glowRadius: _light.glowRadius,
      glowAmount: _light.glowAmount,
      lightCenter: _light.lightLocal,
      lightRadius: _light.lightRadius,
      lightStrength: _light.lightStrength,
      lightDir: _lightDir,
      lightLean: _lightLean,
      child: content,
    );

    if (_focused) {
      surface = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.borderRadius),
          border: Border.all(color: _focusRingColor, width: 2),
        ),
        child: surface,
      );
    }

    Widget button = ConstrainedBox(
      constraints: widget.iconOnly
          ? BoxConstraints.tightFor(width: height, height: height)
          : BoxConstraints(minWidth: height, minHeight: height, maxHeight: height),
      child: surface,
    );

    if (!_enabled) {
      button = Opacity(opacity: 0.42, child: button);
    }

    button = Semantics(
      button: true,
      enabled: _enabled,
      child: Focus(
        canRequestFocus: _enabled,
        onFocusChange: (focused) => setState(() => _focused = focused),
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.space)) {
            _activateFromKeyboard();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: MouseRegion(
          cursor: _enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.forbidden,
          onEnter: (_) {
            if (!_enabled || !widget.swell) return;
            _hovered = true;
            _wake();
          },
          onHover: _enabled && widget.swell ? _handleHoverMove : null,
          onExit: (_) {
            _hovered = false;
            _lightLean = 0.0;
            if (!MediaQuery.disableAnimationsOf(context)) {
              _wake();
            } else {
              setState(() {});
            }
          },
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _handlePointerDown,
            onPointerMove: _handlePointerMove,
            onPointerUp: _handlePointerUp,
            onPointerCancel: _handlePointerCancel,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _enabled ? _handleTap : null,
              onTapCancel: _releasePointer,
              child: button,
            ),
          ),
        ),
      ),
    );

    final tooltip = widget.tooltip;
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }
}

/// Frosted Liquid Glass card (`GlassCard` in `glass-card.tsx`).
class GlassCard extends StatelessWidget {
  final Widget child;
  final GlassMaterial material;
  final Color? tintColor;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;

  const GlassCard({
    super.key,
    required this.child,
    this.material = GlassMaterial.clear,
    this.tintColor,
    this.borderRadius = 28.0,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final body = padding != null ? Padding(padding: padding!, child: child) : child;
    return GlassSurface(
      material: material,
      optics: GlassOptics.card(dark: dark),
      tintColor:
          tintColor ?? (dark ? const Color(0xFF282828) : Colors.white),
      borderRadius: borderRadius,
      child: body,
    );
  }
}
