import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'package:flutter/rendering.dart';
import 'package:prism_ui/color_scheme.dart' as prism_colors;
import 'package:prism_ui/liquid_glass.dart' as prism;

class GlassAppearance extends ThemeExtension<GlassAppearance> {
  const GlassAppearance(this.level, this.blurSidebar);
  final int level;
  final bool blurSidebar;

  static GlassAppearance of(BuildContext context) =>
      Theme.of(context).extension<GlassAppearance>() ??
      const GlassAppearance(0, false);

  @override
  GlassAppearance copyWith({int? level, bool? blurSidebar}) =>
      GlassAppearance(level ?? this.level, blurSidebar ?? this.blurSidebar);

  @override
  GlassAppearance lerp(covariant GlassAppearance? other, double t) =>
      t < .5 ? this : other ?? this;
}

class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    required this.color,
    this.radius = 18,
    this.sidebar = false,
  });

  final Widget child;
  final Color color;
  final double radius;
  final bool sidebar;

  @override
  Widget build(BuildContext context) {
    final appearance = GlassAppearance.of(context);
    final level = sidebar && !appearance.blurSidebar ? 0 : appearance.level;
    if (level == 0) {
      final surface = ColoredBox(color: color, child: child);
      return radius == 0
          ? surface
          : ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: surface,
            );
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    final highlight = dark ? Colors.white : Colors.black;
    final sigma = level > 1 ? 12.0 : 6.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: highlight.withValues(alpha: .13)),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.alphaBlend(
                  highlight.withValues(alpha: dark ? .10 : .04),
                  color.withValues(alpha: .79),
                ),
                color.withValues(alpha: level > 1 ? .57 : .77),
                color.withValues(alpha: .88),
              ],
              stops: const [0, .35, 1],
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

enum GlassRole { dialog, menu, dock }

const glassMenuStyle = MenuStyle(
  padding: WidgetStatePropertyAll(EdgeInsets.zero),
  backgroundColor: WidgetStatePropertyAll(Colors.transparent),
  surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
  elevation: WidgetStatePropertyAll(0),
);

class LiquidGlassLens extends StatelessWidget {
  const LiquidGlassLens({
    super.key,
    required this.child,
    this.radius = 24,
    this.role = GlassRole.dialog,
    this.solidColor,
  });

  final Widget child;
  final double radius;
  final GlassRole role;
  final Color? solidColor;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final shape = RoundedSuperellipseBorder(
      borderRadius: BorderRadius.circular(radius),
    );
    return _PrismPane(
      colors:
          prism_colors.ColorScheme.fromSeed(
            seedColor: colors.primary,
            brightness: colors.brightness,
          ).copyWith(
            surfaceContainer: colors.surfaceContainer,
            surfaceBright: colors.surfaceBright,
          ),
      radius: radius,
      role: role,
      solidColor:
          solidColor ??
          (GlassAppearance.of(context).level == 0
              ? switch (role) {
                  GlassRole.dialog => colors.surfaceContainer,
                  GlassRole.menu ||
                  GlassRole.dock => colors.surfaceContainerHigh,
                }
              : null),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: shape),
        child: child,
      ),
    );
  }
}

class _PrismPane extends SingleChildRenderObjectWidget {
  const _PrismPane({
    required this.colors,
    required this.radius,
    required this.role,
    required this.solidColor,
    required super.child,
  });

  final prism_colors.ColorScheme colors;
  final double radius;
  final GlassRole role;
  final Color? solidColor;

  @override
  _RenderPrismPane createRenderObject(BuildContext context) =>
      _RenderPrismPane(colors, radius, role, solidColor);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPrismPane renderObject,
  ) => renderObject.update(colors, radius, role, solidColor);
}

class _RenderPrismPane extends RenderProxyBox {
  _RenderPrismPane(this._colors, this._radius, this._role, this._solidColor);

  prism_colors.ColorScheme _colors;
  double _radius;
  GlassRole _role;
  Color? _solidColor;
  late final _pane = prism.LiquidGlassPane(markNeedsPaint);

  @override
  bool get alwaysNeedsCompositing => true;

  void update(
    prism_colors.ColorScheme colors,
    double radius,
    GlassRole role,
    Color? solidColor,
  ) {
    if (colors == _colors &&
        radius == _radius &&
        role == _role &&
        solidColor == _solidColor) {
      return;
    }
    _colors = colors;
    _radius = radius;
    _role = role;
    _solidColor = solidColor;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) {
      _pane.clear();
    } else if (_solidColor case final color?) {
      _pane.clear();
      final shape = RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(_radius),
      );
      context.canvas.drawPath(
        shape.getOuterPath(offset & size),
        Paint()..color = color,
      );
    } else {
      _pane.paint(
        context,
        offset & size,
        style: switch (_role) {
          GlassRole.dialog => prism.LiquidGlassStyle.alert(_colors),
          GlassRole.menu => prism.LiquidGlassStyle.menu(_colors),
          GlassRole.dock => prism.LiquidGlassStyle.pill(_colors),
        },
        shape: prism.LiquidGlassCorners.circular(
          _radius,
          shadows: prism.menuShadows(_colors),
          rim: switch (_role) {
            GlassRole.dialog => prism.LiquidGlassRim.alert(_colors),
            GlassRole.menu => prism.LiquidGlassRim.menu(_colors),
            GlassRole.dock => null,
          },
        ),
        steadyFrost: true,
      );
    }
    super.paint(context, offset);
  }

  @override
  void dispose() {
    _pane.dispose();
    super.dispose();
  }
}
