import 'package:flutter/material.dart';

class Palette {
  static const background = Color(0xFF101218);
  static const sidebar = Color(0xFF151922);
  static const surface = Color(0xFF1B202B);
  static const canvas = Color(0xFF121722);
  static const canvasCenter = Color(0xFF1A2436);
  static const raised = Color(0xFF222A38);
  static const hover = Color(0xFF2C3748);
  static const border = Color(0xFF323E51);
  static const controlBorder = Color(0xFF64748E);
  static const dots = Color(0xFF354255);
  static const routeLine = Color(0xFF789BC2);
  static const inactiveRouteLine = Color(0xFF6D7B90);
  static const text = Color(0xFFF1F5FC);
  static const muted = Color(0xFFA9B8CD);
  static const accent = Color(0xFF8DCAFF);
  static const accentWash = Color(0xFF233952);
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

ThemeData vroutTheme() {
  const base = ColorScheme.dark(
    primary: Palette.accent,
    onPrimary: Palette.onAccent,
    surface: Palette.surface,
    onSurface: Palette.text,
    onSurfaceVariant: Palette.muted,
    outline: Palette.border,
    error: Palette.red,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(11));
  final buttonText = const TextStyle(
    fontFamily: 'Manrope',
    fontWeight: FontWeight.w700,
    fontSize: 14,
    height: 1.25,
  );
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Manrope',
    colorScheme: base,
    scaffoldBackgroundColor: Palette.background,
    popupMenuTheme: PopupMenuThemeData(
      color: Palette.raised,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Palette.border),
      ),
      menuPadding: const EdgeInsets.symmetric(vertical: 6),
    ),
    dividerColor: Palette.border,
    dividerTheme: const DividerThemeData(color: Palette.border),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: shape,
        minimumSize: const Size(0, 42),
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Palette.text,
        side: const BorderSide(color: Palette.border),
        shape: shape,
        minimumSize: const Size(0, 42),
        textStyle: buttonText,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: Palette.canvas,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Palette.controlBorder),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Palette.border),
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
  final IconData icon;
  final Color foreground, background;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(9),
    ),
    child: Icon(icon, size: size * .52, color: foreground),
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
