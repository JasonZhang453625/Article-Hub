import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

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

/// Provides a clean, loop-free backdrop snapshot for clear refracting glass
/// across all platforms (Android Impeller/Skia, iOS, Windows, macOS, Web).
///
/// Using `RenderRepaintBoundary.toImage` + `shaders/liquid_glass_surface.frag`
/// guarantees identical optical refraction, screen-edge stability, and
/// compositing inside `Opacity(...)` wrappers on every backend without
/// `BackdropFilter(ImageFilter.shader)` viewport-clipping distortion.
class GlassBackdropGroup extends StatefulWidget {
  final Widget child;
  final bool forceCapture;
  final double pixelRatio;

  const GlassBackdropGroup({
    super.key,
    required this.child,
    this.forceCapture = false,
    this.pixelRatio = 0.85,
  });

  @override
  State<GlassBackdropGroup> createState() => _GlassBackdropGroupState();
}

class _GlassBackdropGroupState extends State<GlassBackdropGroup> {
  late final GlassBackdropController _controller = GlassBackdropController(
    pixelRatio: widget.pixelRatio,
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

  static GlassBackdropController? maybeParentOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<GlassBackdropScope>()
      ?.parent;

  static void invalidate(BuildContext context) {
    maybeOf(context)?.requestCapture();
  }

  @override
  bool updateShouldNotify(GlassBackdropScope oldWidget) =>
      controller != oldWidget.controller || parent != oldWidget.parent;
}

class GlassBackdropController extends ChangeNotifier {
  final double pixelRatio;

  GlassBackdropController({this.pixelRatio = 0.85});

  final GlobalKey boundaryKey = GlobalKey();
  ui.Image? _image;
  Size _capturedSize = Size.zero;
  bool _inFlight = false;
  bool _pending = false;
  bool _disposed = false;
  bool _failed = false;
  DateTime? _lastCapture;
  Timer? _throttleTimer;

  static const _minInterval = Duration(milliseconds: 64);

  ui.Image? get image => _image;
  Size get capturedSize => _capturedSize;

  void requestCapture({bool immediate = false}) {
    if (_disposed || _failed) return;
    if (_inFlight) {
      _pending = true;
      return;
    }
    final now = DateTime.now();
    final elapsed = _lastCapture == null
        ? _minInterval
        : now.difference(_lastCapture!);
    if (!immediate && elapsed < _minInterval) {
      _throttleTimer?.cancel();
      _throttleTimer = Timer(_minInterval - elapsed, () {
        if (!_disposed) _schedulePostFrame();
      });
      return;
    }
    _schedulePostFrame();
  }

  void _schedulePostFrame() {
    if (_disposed || _inFlight || _pending) return;
    _pending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _capture());
  }

  Future<void> _capture() async {
    if (_disposed || !_pending || _inFlight) return;
    _pending = false;
    final renderObject = boundaryKey.currentContext?.findRenderObject();
    if (renderObject is! RenderRepaintBoundary ||
        !renderObject.attached ||
        !renderObject.hasSize ||
        renderObject.size.isEmpty ||
        renderObject.debugNeedsPaint) {
      return;
    }
    _inFlight = true;
    _lastCapture = DateTime.now();
    try {
      final size = renderObject.size;
      final next = await renderObject.toImage(pixelRatio: pixelRatio);
      if (_disposed) {
        next.dispose();
        return;
      }
      final previous = _image;
      _image = next;
      _capturedSize = size;
      notifyListeners();
      if (previous != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
      }
    } catch (error) {
      _failed = true;
      debugPrint('Glass backdrop capture unavailable: $error');
    } finally {
      _inFlight = false;
      if (_pending && !_disposed) {
        _pending = false;
        requestCapture();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _throttleTimer?.cancel();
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

  void _onParentUpdated() {
    _controller?.requestCapture();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = GlassBackdropScope.maybeOf(context);
    final nextParent = GlassBackdropScope.maybeParentOf(context);
    final brightness = Theme.of(context).brightness;
    final changed =
        next != _controller ||
        nextParent != _parentController ||
        brightness != _lastBrightness;
    if (nextParent != _parentController) {
      _parentController?.removeListener(_onParentUpdated);
      nextParent?.addListener(_onParentUpdated);
      _parentController = nextParent;
    }
    _controller = next;
    _lastBrightness = brightness;
    if (changed) {
      _controller?.requestCapture(immediate: true);
    }
  }

  @override
  void dispose() {
    _parentController?.removeListener(_onParentUpdated);
    super.dispose();
  }

  @override
  void didUpdateWidget(GlassBackdropSource oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repaintToken != widget.repaintToken) {
      _controller?.requestCapture();
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return widget.child;
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollEndNotification) {
          controller.requestCapture(immediate: true);
        } else if (notification is ScrollUpdateNotification &&
            (notification.scrollDelta?.abs() ?? 0) > 0.5) {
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
