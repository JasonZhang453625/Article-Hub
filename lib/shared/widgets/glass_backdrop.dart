import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Gives glass controls a clean Flutter scene to sample on the web, where
/// ImageFilter.shader cannot read the existing framebuffer.
class GlassBackdropGroup extends StatefulWidget {
  const GlassBackdropGroup({super.key, required this.child});

  final Widget child;

  @override
  State<GlassBackdropGroup> createState() => _GlassBackdropGroupState();
}

class _GlassBackdropGroupState extends State<GlassBackdropGroup> {
  final _Backdrop _backdrop = _Backdrop();

  @override
  void dispose() {
    _backdrop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => kIsWeb
      ? _BackdropScope(backdrop: _backdrop, child: widget.child)
      : widget.child;
}

class _BackdropScope extends InheritedWidget {
  const _BackdropScope({required this.backdrop, required super.child});

  final _Backdrop backdrop;

  static _Backdrop? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_BackdropScope>()?.backdrop;

  @override
  bool updateShouldNotify(_BackdropScope oldWidget) =>
      backdrop != oldWidget.backdrop;
}

class _Backdrop extends ChangeNotifier {
  final source = GlobalKey();
  ui.Image? image;
  bool _scheduled = false;
  bool _inFlight = false;
  bool _dirty = false;
  bool _disposed = false;
  bool _failed = false;

  void refresh() {
    if (_disposed || _failed) return;
    _dirty = true;
    if (_scheduled || _inFlight) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _capture());
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _capture() async {
    _scheduled = false;
    if (_disposed || !_dirty) return;
    final boundary = source.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary ||
        !boundary.attached ||
        !boundary.hasSize ||
        boundary.size.isEmpty) {
      return;
    }
    _dirty = false;
    _inFlight = true;
    try {
      final next = await boundary.toImage(pixelRatio: 0.85);
      if (_disposed) {
        next.dispose();
        return;
      }
      final previous = image;
      image = next;
      notifyListeners();
      if (previous != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
      }
    } catch (error) {
      _failed = true;
      debugPrint('Could not capture the glass backdrop: $error');
    } finally {
      _inFlight = false;
      if (_dirty) refresh();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    image?.dispose();
    image = null;
    super.dispose();
  }
}

/// Wrap the content only. Keep its glass overlays outside this boundary so
/// their own output never enters the next backdrop image.
class GlassBackdropSource extends StatelessWidget {
  const GlassBackdropSource({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb) return child;
    final backdrop = _BackdropScope.maybeOf(context);
    if (backdrop == null) return child;
    backdrop.refresh();
    return NotificationListener<ScrollNotification>(
      onNotification: (_) {
        backdrop.refresh();
        return false;
      },
      child: _CaptureBoundary(
        key: backdrop.source,
        onPaint: backdrop.refresh,
        child: child,
      ),
    );
  }
}

class _CaptureBoundary extends SingleChildRenderObjectWidget {
  const _CaptureBoundary({
    super.key,
    required this.onPaint,
    required super.child,
  });

  final VoidCallback onPaint;

  @override
  RenderRepaintBoundary createRenderObject(BuildContext context) =>
      _CaptureRenderBox(onPaint);

  @override
  void updateRenderObject(
    BuildContext context,
    _CaptureRenderBox renderObject,
  ) {
    renderObject.onPaint = onPaint;
  }
}

class _CaptureRenderBox extends RenderRepaintBoundary {
  _CaptureRenderBox(this.onPaint);

  VoidCallback onPaint;

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    onPaint();
  }
}

class WebGlassBackdrop extends StatefulWidget {
  const WebGlassBackdrop({
    super.key,
    required this.builder,
    required this.bend,
  });

  final Widget Function(bool refracting) builder;
  final double bend;

  @override
  State<WebGlassBackdrop> createState() => _WebGlassBackdropState();
}

class _WebGlassBackdropState extends State<WebGlassBackdrop> {
  static Future<ui.FragmentProgram?>? _sharedProgram;
  final _paintKey = GlobalKey();
  _Backdrop? _backdrop;
  ui.FragmentShader? _shader;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final backdrop = _BackdropScope.maybeOf(context);
    if (_backdrop == backdrop) return;
    _backdrop = backdrop;
    if (backdrop != null) _load();
  }

  static Future<ui.FragmentProgram?> _program() async {
    try {
      return await ui.FragmentProgram.fromAsset('shaders/glass_scene.frag');
    } catch (error) {
      debugPrint('Web glass shader unavailable: $error');
      return null;
    }
  }

  Future<void> _load() async {
    final program = await (_sharedProgram ??= _program());
    if (mounted && program != null && _shader == null) {
      setState(() => _shader = program.fragmentShader());
    }
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final backdrop = _backdrop;
    final shader = _shader;
    if (backdrop == null || shader == null) return widget.builder(false);
    return ListenableBuilder(
      listenable: backdrop,
      builder: (context, _) {
        if (backdrop.image == null) return widget.builder(false);
        return CustomPaint(
          key: _paintKey,
          painter: _LensPainter(
            backdrop: backdrop,
            surface: _paintKey,
            shader: shader,
            bend: widget.bend,
            base: Theme.of(context).scaffoldBackgroundColor,
          ),
          child: widget.builder(true),
        );
      },
    );
  }
}

class _LensPainter extends CustomPainter {
  const _LensPainter({
    required this.backdrop,
    required this.surface,
    required this.shader,
    required this.bend,
    required this.base,
  });

  final _Backdrop backdrop;
  final GlobalKey surface;
  final ui.FragmentShader shader;
  final double bend;
  final Color base;

  @override
  void paint(Canvas canvas, Size size) {
    final image = backdrop.image;
    final source = backdrop.source.currentContext?.findRenderObject();
    final target = surface.currentContext?.findRenderObject();
    if (image == null ||
        source is! RenderBox ||
        target is! RenderBox ||
        size.isEmpty ||
        !source.hasSize ||
        source.size.isEmpty) {
      return;
    }
    final origin = source.globalToLocal(target.localToGlobal(Offset.zero));
    // Sample in scene coordinates even while the button stretches diagonally.
    final xAxis =
        source.globalToLocal(target.localToGlobal(const Offset(1, 0))) - origin;
    final yAxis =
        source.globalToLocal(target.localToGlobal(const Offset(0, 1))) - origin;
    if (!origin.isFinite || !xAxis.isFinite || !yAxis.isFinite) return;

    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, origin.dx)
      ..setFloat(3, origin.dy)
      ..setFloat(4, xAxis.dx)
      ..setFloat(5, xAxis.dy)
      ..setFloat(6, yAxis.dx)
      ..setFloat(7, yAxis.dy)
      ..setFloat(8, source.size.width)
      ..setFloat(9, source.size.height)
      ..setFloat(10, bend)
      ..setFloat(11, base.r)
      ..setFloat(12, base.g)
      ..setFloat(13, base.b)
      ..setImageSampler(0, image);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_LensPainter oldDelegate) => true;
}
