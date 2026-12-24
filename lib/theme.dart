import 'package:material_ui/material_ui.dart';
import 'glass_surface.dart';

class VroutMark extends StatelessWidget {
  const VroutMark({super.key, this.size = 52});

  final double size;
  static const color = Color(0xFF9197A0);

  @override
  Widget build(BuildContext context) =>
      Icon(Icons.alt_route_rounded, color: color, size: size);
}

class Palette {
  static const background = Color(0xFF101218);
  static const sidebar = Color(0xFF151922);
  static const surface = Color(0xFF1B202B);
  static const canvas = Color(0xFF121722);
  static const canvasCenter = Color(0xFF1A2436);
  static const raised = Color(0xFF222A38);
  static const hover = Color(0xFF2C3748);
  static const border = Color(0xFF323E51);
  static const dots = Color(0xFF354255);
  static const text = Color(0xFFF1F5FC);
  static const muted = Color(0xFFA9B8CD);
  static const accent = Color(0xFF8DCAFF);
  static const onAccent = Color(0xFF0D253B);
  static const green = Color(0xFF80DEBB);
  static const greenWash = Color(0xFF1C3A35);
  static const yellow = Color(0xFFFFD577);
  static const yellowWash = Color(0xFF3D3220);
  static const red = Color(0xFFF3A6A8);
  static const redWash = Color(0xFF472F32);
}

const caption = TextStyle(color: Palette.muted, fontSize: 13, height: 1.4);
const fieldLabel = TextStyle(fontSize: 13, fontWeight: FontWeight.w600);
const mono = TextStyle(
  fontSize: 12,
  height: 1.35,
  fontFeatures: [FontFeature.tabularFigures()],
);
const sectionLabel = TextStyle(
  fontSize: 11,
  height: 1.35,
  color: Palette.muted,
  fontWeight: FontWeight.w700,
  letterSpacing: 1.35,
);

Color contrastingText(Color color) =>
    color.computeLuminance() > .179 ? Colors.black : Colors.white;

ThemeData vroutTheme({
  Color accent = Palette.accent,
  String fontFamily = 'Manrope',
  Brightness brightness = Brightness.dark,
  Color? backgroundColor,
  Color? surfaceColor,
  int glass = 0,
  bool blurSidebar = false,
}) {
  final dark = brightness == Brightness.dark;
  final seeded = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: brightness,
  );
  final background =
      backgroundColor ?? (dark ? Colors.black : const Color(0xFFF8F8F8));
  final surface =
      surfaceColor ??
      (dark ? const Color(0xFF191919) : const Color(0xFFEEEEEE));
  final foreground = contrastingText(background);
  final surfaceForeground = contrastingText(surface);
  Color surfaceTone(double opacity) =>
      Color.alphaBlend(surfaceForeground.withValues(alpha: opacity), surface);
  final base = seeded.copyWith(
    primary: accent,
    onPrimary: contrastingText(accent),
    primaryContainer: Color.alphaBlend(accent.withValues(alpha: .19), surface),
    onPrimaryContainer: surfaceForeground,
    surface: background,
    surfaceContainer: surface,
    surfaceContainerLow: surface,
    surfaceContainerHigh: surfaceTone(.045),
    surfaceContainerHighest: surfaceTone(.085),
    onSurface: foreground,
    onSurfaceVariant: Color.alphaBlend(
      foreground.withValues(alpha: .72),
      background,
    ),
    outline: surfaceTone(.31),
    outlineVariant: surfaceTone(.15),
    error: dark ? Palette.red : seeded.error,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(11));
  final buttonText = TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 14,
    height: 1.25,
  );
  return ThemeData(
    useMaterial3: true,
    extensions: [GlassAppearance(glass, blurSidebar)],
    fontFamily: fontFamily,
    fontFamilyFallback: const ['Manrope', 'Segoe UI'],
    colorScheme: base,
    scaffoldBackgroundColor: base.surface,
    popupMenuTheme: PopupMenuThemeData(
      color: base.surfaceContainerHigh.withValues(alpha: glass == 0 ? 1 : .91),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: base.outlineVariant),
      ),
      menuPadding: const EdgeInsets.symmetric(vertical: 6),
    ),
    dividerColor: base.outlineVariant,
    dividerTheme: DividerThemeData(color: base.outlineVariant),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: shape,
        minimumSize: const Size(0, 42),
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: base.onSurface,
        side: BorderSide(color: base.outlineVariant),
        shape: shape,
        minimumSize: const Size(0, 42),
        textStyle: buttonText,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: base.surfaceContainerLow,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: base.outline),
      ),
    ),
    dialogTheme: DialogThemeData(
      barrierColor: Colors.black.withValues(alpha: .44),
      backgroundColor: base.surfaceContainer.withValues(
        alpha: glass == 0 ? 1 : .94,
      ),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: base.outlineVariant),
      ),
    ),
  );
}

class IconTile extends StatelessWidget {
  const IconTile(
    this.icon,
    this.foreground,
    this.background, {
    super.key,
    this.size = 36,
  });
  const IconTile.accent(this.icon, {super.key, this.size = 36})
    : foreground = null,
      background = null;

  final IconData icon;
  final Color? foreground, background;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: background ?? Theme.of(context).colorScheme.primaryContainer,
      borderRadius: BorderRadius.circular(9),
    ),
    child: Icon(
      icon,
      size: size * .52,
      color: foreground ?? Theme.of(context).colorScheme.primary,
    ),
  );
}

class StatusDot extends StatelessWidget {
  const StatusDot(this.color, {super.key});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 7,
    height: 7,
    decoration: BoxDecoration(shape: BoxShape.circle, color: color),
  );
}
