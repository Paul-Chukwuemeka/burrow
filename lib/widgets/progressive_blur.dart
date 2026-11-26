import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// The edge a [ProgressiveBlur] is strongest at. The blur eases to sharp at the
/// opposite edge.
enum ProgressiveBlurDirection {
  /// Strong at the top edge, sharp at the bottom.
  topToBottom,

  /// Strong at the bottom edge, sharp at the top.
  bottomToTop,
}

/// A graduated backdrop blur: a gaussian frost that is strongest at one edge
/// and fades to perfectly sharp at the other.
///
/// A plain [BackdropFilter] cannot be faded with a gradient mask, because the
/// captured backdrop is not part of an ancestor [ShaderMask] or [Opacity]
/// layer on Impeller. This widget instead passes a fragment shader to
/// [ui.ImageFilter.shader] as the backdrop filter itself, so the engine binds
/// the captured backdrop to the shader. The shader runs a separable gaussian
/// whose sigma follows the gradient, giving a smooth ramp in one backdrop
/// capture.
///
/// The shader ships as `shaders/fab_blur.frag`. On backends without shader
/// filters it falls back to a uniform blur.
class ProgressiveBlur extends StatefulWidget {
  const ProgressiveBlur({
    super.key,
    this.maxSigma = 22,
    this.direction = ProgressiveBlurDirection.bottomToTop,
    this.falloff = 1.35,
  });

  /// Blur sigma in logical pixels at the strong edge. Zero means no blur.
  final double maxSigma;

  /// Which edge is blurred most.
  final ProgressiveBlurDirection direction;

  /// Gradient gamma. Values above 1 keep the blur concentrated near the strong
  /// edge and ease to sharp earlier.
  final double falloff;

  @override
  State<ProgressiveBlur> createState() => _ProgressiveBlurState();
}

/// Compiles the blur shader ahead of first use. Safe to call more than once and
/// never throws. Call after `WidgetsFlutterBinding.ensureInitialized()`.
Future<void> preloadProgressiveBlur() => _ProgressiveBlurState.load();

class _ProgressiveBlurState extends State<ProgressiveBlur> {
  static ui.FragmentProgram? _program;
  static Future<ui.FragmentProgram>? _loading;

  ui.FragmentShader? _horizontal;
  ui.FragmentShader? _vertical;

  static Future<void> load() async {
    if (_program != null || !ui.ImageFilter.isShaderFilterSupported) return;
    try {
      _program = await (_loading ??= ui.FragmentProgram.fromAsset(
        'shaders/fab_blur.frag',
      ));
    } catch (error) {
      _loading = null;
      debugPrint('progressive blur shader unavailable: $error');
    }
  }

  @override
  void initState() {
    super.initState();
    if (!ui.ImageFilter.isShaderFilterSupported) return;
    if (_program != null) {
      _makeShaders();
      return;
    }
    load().then((_) {
      if (mounted && _program != null) setState(_makeShaders);
    });
  }

  void _makeShaders() {
    final program = _program;
    if (program == null || _horizontal != null) return;
    _horizontal = program.fragmentShader();
    _vertical = program.fragmentShader();
  }

  @override
  void dispose() {
    _horizontal?.dispose();
    _vertical?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.maxSigma <= 0) return const SizedBox.expand();

    final horizontal = _horizontal;
    final vertical = _vertical;
    if (horizontal == null ||
        vertical == null ||
        !ui.ImageFilter.isShaderFilterSupported) {
      // Graceful fallback: a uniform frost. The shader normally loads long
      // before the menu opens, so this is only a first-frame or unsupported
      // backend path.
      return ClipRect(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: widget.maxSigma * 0.6,
            sigmaY: widget.maxSigma * 0.6,
          ),
          child: const SizedBox.expand(),
        ),
      );
    }

    return ClipRect(
      child: _ProgressiveBlurLayer(
        horizontal: horizontal,
        vertical: vertical,
        maxSigma: widget.maxSigma,
        falloff: widget.falloff,
        direction: widget.direction,
        devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _ProgressiveBlurLayer extends SingleChildRenderObjectWidget {
  const _ProgressiveBlurLayer({
    required this.horizontal,
    required this.vertical,
    required this.maxSigma,
    required this.falloff,
    required this.direction,
    required this.devicePixelRatio,
    required Widget super.child,
  });

  final ui.FragmentShader horizontal;
  final ui.FragmentShader vertical;
  final double maxSigma;
  final double falloff;
  final ProgressiveBlurDirection direction;
  final double devicePixelRatio;

  @override
  _RenderProgressiveBlur createRenderObject(BuildContext context) =>
      _RenderProgressiveBlur(
        horizontal: horizontal,
        vertical: vertical,
        maxSigma: maxSigma,
        falloff: falloff,
        direction: direction,
        devicePixelRatio: devicePixelRatio,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderProgressiveBlur renderObject,
  ) {
    renderObject
      ..horizontal = horizontal
      ..vertical = vertical
      ..maxSigma = maxSigma
      ..falloff = falloff
      ..direction = direction
      ..devicePixelRatio = devicePixelRatio;
  }
}

class _RenderProgressiveBlur extends RenderProxyBox {
  _RenderProgressiveBlur({
    required ui.FragmentShader horizontal,
    required ui.FragmentShader vertical,
    required double maxSigma,
    required double falloff,
    required ProgressiveBlurDirection direction,
    required double devicePixelRatio,
  }) : _horizontal = horizontal,
       _vertical = vertical,
       _maxSigma = maxSigma,
       _falloff = falloff,
       _direction = direction,
       _devicePixelRatio = devicePixelRatio;

  ui.FragmentShader _horizontal;
  ui.FragmentShader _vertical;
  double _maxSigma;
  double _falloff;
  ProgressiveBlurDirection _direction;
  double _devicePixelRatio;

  final _layer = LayerHandle<BackdropFilterLayer>();

  set horizontal(ui.FragmentShader value) {
    if (identical(_horizontal, value)) return;
    _horizontal = value;
    markNeedsPaint();
  }

  set vertical(ui.FragmentShader value) {
    if (identical(_vertical, value)) return;
    _vertical = value;
    markNeedsPaint();
  }

  set maxSigma(double value) {
    if (_maxSigma == value) return;
    _maxSigma = value;
    markNeedsPaint();
  }

  set falloff(double value) {
    if (_falloff == value) return;
    _falloff = value;
    markNeedsPaint();
  }

  set direction(ProgressiveBlurDirection value) {
    if (_direction == value) return;
    _direction = value;
    markNeedsPaint();
  }

  set devicePixelRatio(double value) {
    if (_devicePixelRatio == value) return;
    _devicePixelRatio = value;
    markNeedsPaint();
  }

  @override
  void dispose() {
    _layer.layer = null;
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null || _maxSigma <= 0) {
      _layer.layer = null;
      super.paint(context, offset);
      return;
    }

    // FlutterFragCoord() is in the backdrop layer's coordinate space, so the
    // gradient region must be resolved at paint time, not build time.
    final origin = localToGlobal(Offset.zero);
    _configure(_horizontal, 0, origin);
    _configure(_vertical, 1, origin);

    final layer = (_layer.layer ??= BackdropFilterLayer())
      ..filter = ui.ImageFilter.compose(
        outer: ui.ImageFilter.shader(_vertical),
        inner: ui.ImageFilter.shader(_horizontal),
      );
    context.pushLayer(layer, super.paint, offset);
  }

  void _configure(ui.FragmentShader shader, double axis, Offset origin) {
    final ratio = _devicePixelRatio;
    shader
      ..setFloat(2, _maxSigma * ratio)
      ..setFloat(3, _falloff)
      ..setFloat(4, _direction.index.toDouble())
      ..setFloat(5, axis)
      ..setFloat(6, origin.dx * ratio)
      ..setFloat(7, origin.dy * ratio)
      ..setFloat(8, size.width * ratio)
      ..setFloat(9, size.height * ratio);
  }
}
