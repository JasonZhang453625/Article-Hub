import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

/// Exact spring parameters ported from liquidglass.onemorethink.dev (`engine.ts`).
class GlassSpringParams {
  final double omega;
  final double zeta;

  const GlassSpringParams({required this.omega, required this.zeta});

  /// Constructs a spring from period/response seconds and bounce (0..1).
  factory GlassSpringParams.response(double seconds, {double bounce = 0.0}) {
    final s = math.max(seconds, 0.04);
    final omega = (2 * math.pi) / s;
    final zeta = (1.0 - bounce).clamp(0.08, 1.0);
    return GlassSpringParams(omega: omega, zeta: zeta);
  }
}

/// Canonical spring presets matching liquidglass.onemorethink.dev.
abstract final class GlassSprings {
  static const press = GlassSpringParams(omega: 16, zeta: 0.6);
  static const hoverX = GlassSpringParams(omega: 17, zeta: 0.42);
  static const hoverY = GlassSpringParams(omega: 12, zeta: 0.34);
  static const dropletOut = GlassSpringParams(omega: 5, zeta: 0.72);
  static const dropletIn = GlassSpringParams(omega: 13, zeta: 0.7);
  static const slide = GlassSpringParams(omega: 14, zeta: 0.75);
  static const drag = GlassSpringParams(omega: 40, zeta: 0.999);
  static const glowRise = GlassSpringParams(omega: 60, zeta: 1.0);
  static const glowFade = GlassSpringParams(omega: 5.5, zeta: 1.0);
  static const glowSpread = GlassSpringParams(omega: 5.0, zeta: 1.0);
  static const glowBriefRise = GlassSpringParams(omega: 90, zeta: 1.0);
  static const glowBriefFade = GlassSpringParams(omega: 11, zeta: 1.0);
  static const glowBriefSpread = GlassSpringParams(omega: 10, zeta: 1.0);
  static final lightRise = GlassSpringParams.response(0.24, bounce: 0.2);
  static final lightFade = GlassSpringParams.response(0.42, bounce: 0.0);
  static final pullRelease = GlassSpringParams.response(0.50, bounce: 0.42);
}

/// Analytic damped harmonic oscillator (`stepSpring` in `engine.ts`).
/// Returns `true` while moving and snaps cleanly to `target` once settled so
/// tickers can stop completely at rest.
class GlassSpring {
  double x;
  double v;

  GlassSpring([this.x = 0.0, this.v = 0.0]);

  void snap(double target) {
    x = target;
    v = 0.0;
  }

  bool step(double target, GlassSpringParams params, double dt) {
    final safeDt = dt.clamp(0.0, 1.0 / 30.0);
    final omega = params.omega;
    final zeta = params.zeta;
    final d = x - target;
    if (zeta > 0.9995) {
      final b = v + omega * d;
      final e = math.exp(-omega * safeDt);
      x = target + (d + b * safeDt) * e;
      v = (v - omega * b * safeDt) * e;
    } else {
      final wd = omega * math.sqrt(1.0 - zeta * zeta);
      final b = (v + zeta * omega * d) / wd;
      final e = math.exp(-zeta * omega * safeDt);
      final cos = math.cos(wd * safeDt);
      final sin = math.sin(wd * safeDt);
      final nx = (d * cos + b * sin) * e;
      x = target + nx;
      v = e * wd * (b * cos - d * sin) - zeta * omega * nx;
    }
    final scale = math.max(1.0, target.abs());
    final settled = (x - target).abs() < 5e-4 * scale && v.abs() < 0.005 * scale;
    if (settled) {
      x = target;
      v = 0.0;
    }
    return !settled;
  }
}

/// iOS-style rubber band curve (`rubberBand` in `engine.ts`).
double glassRubberBand(double offset, double limit, [double resistance = 0.55]) {
  if (limit <= 0 || offset == 0) return 0.0;
  final sign = offset < 0 ? -1.0 : 1.0;
  return sign * limit * (1.0 - 1.0 / ((offset.abs() * resistance) / limit + 1.0));
}

double glassSmoothstep(double a, double b, double v) {
  final t = ((v - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3.0 - 2.0 * t);
}

double glassLerp(double a, double b, double t) => a + (b - a) * t;

/// Manages press GLOW (`L^(1/(1+glow))`) and white pointer LIGHT from `engine.ts`.
class GlassPressLightState {
  Offset _glowLocal = Offset.zero;
  Offset _lightLocal = Offset.zero;
  double _glowTargetAmount = 0.0;
  double _glowHold = 0.0;
  double _glowBaseReach = 64.0;
  double _glowSpreadReach = 120.0;
  bool _brief = false;
  bool _held = false;
  double _lightRadius = 72.0;

  final GlassSpring _glowAmount = GlassSpring(0.0);
  final GlassSpring _glowRadius = GlassSpring(64.0);
  final GlassSpring _lightStrength = GlassSpring(0.0);

  Offset get glowLocal => _glowLocal;
  double get glowAmount => _glowAmount.x.clamp(0.0, 10.0);
  double get glowRadius => math.max(12.0, _glowRadius.x);

  Offset get lightLocal => _lightLocal;
  double get lightStrength => _lightStrength.x.clamp(0.0, 1.0);
  double get lightRadius => _lightRadius;

  bool get isLit => glowAmount > 0.01 || lightStrength > 0.01;

  /// Triggers a full button press GLOW + LIGHT at [localPos] relative to center.
  void pressDown(Offset localFromCenter, Size size, {required bool isButton}) {
    final shorter = math.max(24.0, math.min(size.width, size.height));
    final longer = math.max(24.0, math.max(size.width, size.height));
    final isSmall = longer <= shorter * 2.1;

    _lightLocal = localFromCenter;
    _lightRadius = (longer * 0.9).clamp(36.0, 180.0);
    _held = true;

    if (isButton) {
      _brief = false;
      _glowLocal = localFromCenter;
      _glowBaseReach = shorter * (isSmall ? 0.7 : 1.65);
      _glowSpreadReach = _glowBaseReach + shorter * (isSmall ? 0.7 : 3.0);
      _glowRadius.snap(_glowBaseReach);
      _glowTargetAmount = math.min(_glowAmount.x + 2.8, 3.55 * 2.2);
      _glowHold = 0.20;
    }
  }

  /// Triggers a soft, brief arrival glow (`GLOW_BRIEF` for `GlassLens` landing).
  void triggerBrief(Offset localFromCenter, Size size) {
    final shorter = math.max(24.0, math.min(size.width, size.height));
    _brief = true;
    _glowLocal = localFromCenter;
    _glowBaseReach = shorter * 1.1;
    _glowSpreadReach = shorter * 2.2;
    _glowRadius.snap(_glowBaseReach);
    _glowTargetAmount = 1.5;
    _glowHold = 0.05;
  }

  void release() {
    _held = false;
  }

  void reset() {
    _held = false;
    _glowHold = 0.0;
    _glowTargetAmount = 0.0;
    _glowAmount.snap(0.0);
    _lightStrength.snap(0.0);
  }

  bool step(double dt, {required bool reducedMotion}) {
    if (reducedMotion) {
      reset();
      return false;
    }
    var moving = false;

    if (_glowHold > 0) {
      _glowHold = math.max(0.0, _glowHold - dt);
      moving = true;
      final rise = _brief ? GlassSprings.glowBriefRise : GlassSprings.glowRise;
      if (_glowAmount.step(_glowTargetAmount, rise, dt)) moving = true;
    } else {
      final fade = _brief ? GlassSprings.glowBriefFade : GlassSprings.glowFade;
      final spread = _brief
          ? GlassSprings.glowBriefSpread
          : GlassSprings.glowSpread;
      if (_glowAmount.step(0.0, fade, dt)) moving = true;
      if (_glowAmount.x > 0.005) {
        if (_glowRadius.step(_glowSpreadReach, spread, dt)) moving = true;
      }
    }

    final lightParams = _held ? GlassSprings.lightRise : GlassSprings.lightFade;
    if (_lightStrength.step(_held ? 1.0 : 0.0, lightParams, dt)) {
      moving = true;
    }
    return moving;
  }
}

/// Manages gel-like rubber-band pull and stretch (`PULL` in `engine.ts`).
class GlassPullState {
  bool _active = false;
  Offset _anchorGlobal = Offset.zero;
  Size _size = const Size(48, 48);
  Offset _target = Offset.zero;

  final GlassSpring _x = GlassSpring(0.0);
  final GlassSpring _y = GlassSpring(0.0);

  Offset get offset => Offset(_x.x, _y.x);
  bool get isActive => _active;

  /// Horizontal/vertical gel stretch factors keeping area roughly conserved.
  double get stretchX => _stretchAxis(_x.x, _x.v, _size.width, _y.x, _y.v, _size.height);
  double get stretchY => _stretchAxis(_y.x, _y.v, _size.height, _x.x, _x.v, _size.width);

  double _stretchAxis(
    double primary,
    double primaryV,
    double primarySize,
    double cross,
    double crossV,
    double crossSize,
  ) {
    final maxDim = math.max(_size.width, _size.height);
    final cap = maxDim <= 72.0 ? 0.18 : 0.11;
    final pStrain = ((primary.abs() * 0.5) / math.max(primarySize, 24.0) +
            primaryV.abs() * 6e-5)
        .clamp(0.0, cap);
    final cStrain = ((cross.abs() * 0.5) / math.max(crossSize, 24.0) +
            crossV.abs() * 6e-5)
        .clamp(0.0, cap);
    return (1.0 + pStrain) / math.sqrt(1.0 + cStrain);
  }

  void begin(Offset globalPos, Size size) {
    _active = true;
    _anchorGlobal = globalPos;
    _size = size;
    _target = Offset.zero;
  }

  void update(Offset globalPos) {
    if (!_active) return;
    final delta = globalPos - _anchorGlobal;
    final maxDim = math.max(_size.width, _size.height);
    final limit = maxDim <= 72.0
        ? 4.0 + 0.15 * maxDim
        : math.min(10.0, 3.0 + 0.04 * maxDim);
    _target = Offset(
      glassRubberBand(delta.dx, limit, 0.55),
      glassRubberBand(delta.dy, limit, 0.55),
    );
  }

  void end() {
    _active = false;
    _target = Offset.zero;
  }

  void reset() {
    _active = false;
    _target = Offset.zero;
    _x.snap(0.0);
    _y.snap(0.0);
  }

  bool step(double dt, {required bool reducedMotion}) {
    if (reducedMotion) {
      reset();
      return false;
    }
    final maxDim = math.max(_size.width, _size.height);
    final params = _active
        ? GlassSpringParams.response(0.18 + 5e-4 * maxDim, bounce: 0.0)
        : GlassSprings.pullRelease;
    final mx = _x.step(_target.dx, params, dt);
    final my = _y.step(_target.dy, params, dt);
    return mx || my;
  }
}
