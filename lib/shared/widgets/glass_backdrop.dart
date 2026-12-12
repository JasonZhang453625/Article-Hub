import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

/// Shared 1x1 transparent image so FragmentShaders that declare a `sampler2D`
/// always have a valid texture bound even when rendering tinted or overlay modes.
class GlassShaderTextures {
  static ui.Image? _blank;
  static Future<ui.Image>? _loading;

  static ui.Image? get blank => _blank;

  static Future<ui.Image> ensureBlank() {
    if (_blank != null) return Future.value(_blank!);
    return _loading ??= _createBlank();
  }

  static Future<ui.Image> _createBlank() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 1, 1),
      Paint()..color = const Color(0x00000000),
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(1, 1);
    picture.dispose();
    _blank = image;
    return image;
  }
}

/// Shares the content painted behind glass controls without capturing the
/// controls themselves. Only the first sampler per frame records the source.
class GlassBackdropGroup extends StatefulWidget {
  final Widget child;
  final bool forceCapture;
  final double pixelRatio;

  const GlassBackdropGroup({
    super.key,
    required this.child,
    this.forceCapture = false,
    this.pixelRatio = 1.5,
  });

  @override
  State<GlassBackdropGroup> createState() => _GlassBackdropGroupState();
}

class _GlassBackdropGroupState extends State<GlassBackdropGroup> {
  late final GlassBackdropController _controller = GlassBackdropController(
    pixelRatio: widget.pixelRatio,
    refreshOnPaint: widget.forceCapture,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final parent = GlassBackdropScope.maybeOf(context);
    return GlassBackdropScope(
      controller: _controller,
      parent: parent,
      child: widget.child,
    );
  }
}

class GlassBackdropScope extends InheritedWidget {
  final GlassBackdropController? controller;
  final GlassBackdropController? parent;

  const GlassBackdropScope({
    super.key,
    required this.controller,
    this.parent,
    required super.child,
  });

  static GlassBackdropController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<GlassBackdropScope>()
      ?.controller;

  static GlassBackdropController? maybeParentOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GlassBackdropScope>()?.parent;

  static void invalidate(BuildContext context) {
    maybeOf(context)?.requestCapture();
  }

  @override
  bool updateShouldNotify(GlassBackdropScope oldWidget) =>
      controller != oldWidget.controller || parent != oldWidget.parent;
}

class GlassBackdropController extends ChangeNotifier {
  final double pixelRatio;
  final bool refreshOnPaint;

  GlassBackdropController({this.pixelRatio = 1.5, this.refreshOnPaint = false});

  final GlobalKey boundaryKey = GlobalKey();
  ui.Image? _image;

  bool _dirty = true;
  bool _disposed = false;
  bool _reportedFailure = false;
  Duration? _lastFrame;

  void requestCapture() {
    if (_disposed) return;
    _dirty = true;
    notifyListeners();
  }

  /// Read during paint, after the source and before the glass overlay.
  /// A moving lens also needs the current dock labels on animation frames
  /// that have no scroll event. Static pages can reuse the previous image.
  ui.Image? frameImage() {
    if (_disposed) return null;
    final binding = SchedulerBinding.instance;
    final time = binding.currentFrameTimeStamp;
    if (_lastFrame == time || (!_dirty && !refreshOnPaint)) return _image;
    final source = boundaryKey.currentContext?.findRenderObject();
    if (source is! RenderRepaintBoundary ||
        !source.attached ||
        !source.hasSize ||
        source.size.isEmpty ||
        (kDebugMode && source.debugNeedsPaint)) {
      return null;
    }
    try {
      final next = source.toImageSync(pixelRatio: pixelRatio);
      final old = _image;
      _image = next;
      _dirty = false;
      _lastFrame = time;
      if (old != null) {
        binding.addPostFrameCallback((_) => old.dispose());
      }
    } catch (error) {
      if (!_reportedFailure) {
        debugPrint('Glass backdrop unavailable: $error');
        _reportedFailure = true;
      }
      return null;
    }
    return _image;
  }

  @override
  void dispose() {
    _disposed = true;
    _image?.dispose();
    _image = null;
    super.dispose();
  }
}

/// Marks the content layer behind glass controls. Glass overlays MUST sit
/// outside this widget so they are never captured into their own backdrop.
class GlassBackdropSource extends StatefulWidget {
  final Widget child;
  final Object? repaintToken;

  const GlassBackdropSource({
    super.key,
    required this.child,
    this.repaintToken,
  });

  @override
  State<GlassBackdropSource> createState() => _GlassBackdropSourceState();
}

class _GlassBackdropSourceState extends State<GlassBackdropSource> {
  GlassBackdropController? _controller;
  GlassBackdropController? _parentController;
  Brightness? _lastBrightness;
  MediaQueryData? _layout;

  @override
  void initState() {
    super.initState();
    PaintingBinding.instance.systemFonts.addListener(_invalidate);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller?.requestCapture();
    });
  }

  void _invalidate() {
    _controller?.requestCapture();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = GlassBackdropScope.maybeOf(context);
    final nextParent = GlassBackdropScope.maybeParentOf(context);
    final brightness = Theme.of(context).brightness;
    final metrics = MediaQuery.of(context);
    final changed =
        next != _controller ||
        nextParent != _parentController ||
        brightness != _lastBrightness ||
        metrics != _layout;
    _layout = metrics;
    if (nextParent != _parentController) {
      _parentController?.removeListener(_invalidate);
      nextParent?.addListener(_invalidate);
      _parentController = nextParent;
    }
    _controller = next;
    _lastBrightness = brightness;
    if (changed) {
      _controller?.requestCapture();
    }
  }

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_invalidate);
    _parentController?.removeListener(_invalidate);
    super.dispose();
  }

  @override
  void didUpdateWidget(GlassBackdropSource oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repaintToken != widget.repaintToken ||
        (_controller?.refreshOnPaint == false &&
            oldWidget.child != widget.child)) {
      _controller?.requestCapture();
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return widget.child;
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollEndNotification ||
            notification is ScrollUpdateNotification) {
          controller.requestCapture();
        }
        return false;
      },
      child: RepaintBoundary(
        key: controller.boundaryKey,
        // Expose the outer parent backdrop (never `controller` itself) so nested
        // glass docks can refract the page behind them while sibling lenses
        // refract the dock + labels cleanly without feedback loops.
        child: GlassBackdropScope(
          controller: _parentController,
          child: widget.child,
        ),
      ),
    );
  }
}
