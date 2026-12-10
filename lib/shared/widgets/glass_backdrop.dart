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

/// Provides a clean, loop-free backdrop snapshot for clear refracting glass on
/// platforms where `ui.ImageFilter.isShaderFilterSupported` is false (Web, Skia,
/// Windows), or when `forceCapture` is enabled (such as a local tab-bar lens
/// refracting its own labels).
///
/// On Impeller (Android / iOS), full-screen floating glass uses
/// `BackdropFilter(filter: ui.ImageFilter.shader(...))` directly at 60/120fps
/// with zero texture readback.
class GlassBackdropGroup extends StatefulWidget {
  final Widget child;
  final bool forceCapture;

  const GlassBackdropGroup({
    super.key,
    required this.child,
    this.forceCapture = false,
  });

  @override
  State<GlassBackdropGroup> createState() => _GlassBackdropGroupState();
}

class _GlassBackdropGroupState extends State<GlassBackdropGroup> {
  final GlassBackdropController _controller = GlassBackdropController();

  bool get _enabled =>
      widget.forceCapture || !ui.ImageFilter.isShaderFilterSupported;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled) return widget.child;
    return GlassBackdropScope(controller: _controller, child: widget.child);
  }
}

class GlassBackdropScope extends InheritedWidget {
  final GlassBackdropController? controller;

  const GlassBackdropScope({
    super.key,
    required this.controller,
    required super.child,
  });

  static GlassBackdropController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<GlassBackdropScope>()
      ?.controller;

  static void invalidate(BuildContext context) {
    maybeOf(context)?.requestCapture();
  }

  @override
  bool updateShouldNotify(GlassBackdropScope oldWidget) =>
      controller != oldWidget.controller;
}

class GlassBackdropController extends ChangeNotifier {
  final GlobalKey boundaryKey = GlobalKey();
  ui.Image? _image;
  Size _capturedSize = Size.zero;
  bool _inFlight = false;
  bool _pending = false;
  bool _disposed = false;
  bool _failed = false;
  DateTime? _lastCapture;
  Timer? _throttleTimer;

  static const _minInterval = Duration(milliseconds: 48);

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
      final next = await renderObject.toImage(pixelRatio: 0.75);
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
  Brightness? _lastBrightness;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = GlassBackdropScope.maybeOf(context);
    final brightness = Theme.of(context).brightness;
    final changed = next != _controller || brightness != _lastBrightness;
    _controller = next;
    _lastBrightness = brightness;
    if (changed) {
      _controller?.requestCapture(immediate: true);
    }
  }

  @override
  void didUpdateWidget(GlassBackdropSource oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repaintToken != widget.repaintToken) {
      _controller?.requestCapture(immediate: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return widget.child;
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollUpdateNotification ||
            notification is ScrollEndNotification) {
          controller.requestCapture(
            immediate: notification is ScrollEndNotification,
          );
        }
        return false;
      },
      child: RepaintBoundary(
        key: controller.boundaryKey,
        // Prevent glass widgets inside the captured scene from sampling the
        // very backdrop texture that captures themselves.
        child: GlassBackdropScope(controller: null, child: widget.child),
      ),
    );
  }
}
