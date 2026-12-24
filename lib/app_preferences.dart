import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'interface_strings.dart';
import 'core_options.dart';

enum AccentChoice {
  blue('Голубой', Palette.accent),
  emerald('Изумруд', Color(0xFF80DEBB)),
  amethyst('Аметист', Color(0xFFD0B4FF)),
  coral('Коралл', Color(0xFFFFAA9B)),
  amber('Янтарь', Color(0xFFFFD577)),
  monochrome('Монохром', Color(0xFFE0E6EF)),
  pink('Розовый', Color(0xFFFF82BC)),
  red('Красный', Color(0xFFFF9294)),
  orange('Оранжевый', Color(0xFFFFAB62));

  const AccentChoice(this.label, this.color);
  final String label;
  final Color color;
}

enum InterfaceFont {
  manrope('Manrope', 'Manrope'),
  system('Системный · Segoe UI', 'Segoe UI'),
  arial('Arial', 'Arial'),
  mono('Моноширинный · Consolas', 'Consolas');

  const InterfaceFont(this.label, this.family);
  final String label, family;
}

enum AppLanguage {
  russian('Русский', Locale('ru')),
  english('English', Locale('en')),
  spanish('Español', Locale('es')),
  french('Français', Locale('fr')),
  japanese('日本語', Locale('ja')),
  korean('한국어', Locale('ko')),
  chinese('简体中文', Locale('zh')),
  system('Системный / System', null);

  const AppLanguage(this.label, this.locale);
  final String label;
  final Locale? locale;
}

String uiText(BuildContext context, String russian, String english) {
  final language = Localizations.maybeLocaleOf(context)?.languageCode ?? 'ru';
  return language == 'ru' ? russian : localizedInterface(language, english);
}

enum TabMotion { fade, slide, none }

enum GlassLevel { none, standard, maximum }

enum CanvasPattern { dots, grid, diagonal, plain }

enum DockPlacement { floating, fixed }

enum AppHotkey {
  connection(
    LogicalKeyboardKey.keyC,
    'Подключить или отключить',
    'Toggle connection',
  ),
  panel(LogicalKeyboardKey.keyP, 'Открыть панель', 'Open dashboard'),
  tools(LogicalKeyboardKey.keyT, 'Открыть инструменты', 'Open tools'),
  sidebar(
    LogicalKeyboardKey.keyM,
    'Свернуть или развернуть меню',
    'Toggle sidebar',
  );

  const AppHotkey(this.key, this.russian, this.english);
  final LogicalKeyboardKey key;
  final String russian, english;
}

class KeyBinding {
  const KeyBinding(
    this.key, {
    this.ctrl = true,
    this.alt = true,
    this.shift = false,
  });

  final LogicalKeyboardKey key;
  final bool ctrl, alt, shift;

  SingleActivator get activator => SingleActivator(
    key,
    control: ctrl,
    alt: alt,
    shift: shift,
    includeRepeats: false,
  );
  String get label => [
    if (ctrl) 'Ctrl',
    if (alt) 'Alt',
    if (shift) 'Shift',
    key.keyLabel,
  ].join(' + ');

  static KeyBinding? decode(Object? data) {
    if (data is! List || data.length != 4 || data[0] is! int) return null;
    final key = LogicalKeyboardKey.findKeyByKeyId(data[0] as int);
    if (key == null || !(data[1] == true || data[2] == true)) return null;
    return KeyBinding(
      key,
      ctrl: data[1] == true,
      alt: data[2] == true,
      shift: data[3] == true,
    );
  }

  List<Object> toJson() => [key.keyId, ctrl, alt, shift];
}

class AppPreferences {
  const AppPreferences({
    this.accent = AccentChoice.blue,
    this.font = InterfaceFont.manrope,
    this.closeToTray = true,
    this.startInTray = false,
    this.autoConnect = false,
    this.runAsAdmin = true,
    this.pingOptions,
    this.language = AppLanguage.russian,
    this.tabMotion = TabMotion.fade,
    this.installedFont = '',
    this.hotkeys = const {},
    this.customAccent,
    this.backgroundColor,
    this.surfaceColor,
    this.canvasPattern = CanvasPattern.dots,
    this.glass = GlassLevel.standard,
    this.sidebarBlur = false,
    this.dock = DockPlacement.floating,
    this.textScale,
  });

  final AccentChoice accent;
  final InterfaceFont font;
  final bool closeToTray, startInTray, autoConnect, runAsAdmin;
  final CoreOptions? pingOptions;
  final AppLanguage language;
  final TabMotion tabMotion;
  final String installedFont;
  final Map<AppHotkey, KeyBinding?> hotkeys;
  final bool sidebarBlur;
  final Color? customAccent, backgroundColor, surfaceColor;
  final CanvasPattern canvasPattern;
  final GlassLevel glass;
  final DockPlacement dock;
  final double? textScale;

  Color get seed => customAccent ?? accent.color;

  String get fontFamily => installedFont.isEmpty ? font.family : installedFont;
  KeyBinding? binding(AppHotkey action) =>
      hotkeys.containsKey(action) ? hotkeys[action] : KeyBinding(action.key);

  AppPreferences copyWith({
    AccentChoice? accent,
    InterfaceFont? font,
    bool? closeToTray,
    bool? startInTray,
    bool? autoConnect,
    bool? runAsAdmin,
    CoreOptions? pingOptions,
    AppLanguage? language,
    TabMotion? tabMotion,
    String? installedFont,
    Map<AppHotkey, KeyBinding?>? hotkeys,
    Color? customAccent,
    Color? backgroundColor,
    Color? surfaceColor,
    CanvasPattern? canvasPattern,
    bool resetAccent = false,
    bool resetBackground = false,
    bool resetSurface = false,
    GlassLevel? glass,
    bool? sidebarBlur,
    DockPlacement? dock,
    double? textScale,
    bool systemTextScale = false,
  }) => AppPreferences(
    accent: accent ?? this.accent,
    font: font ?? this.font,
    closeToTray: closeToTray ?? this.closeToTray,
    startInTray: startInTray ?? this.startInTray,
    autoConnect: autoConnect ?? this.autoConnect,
    runAsAdmin: runAsAdmin ?? this.runAsAdmin,
    pingOptions: pingOptions ?? this.pingOptions,
    language: language ?? this.language,
    tabMotion: tabMotion ?? this.tabMotion,
    installedFont: installedFont ?? this.installedFont,
    hotkeys: hotkeys ?? this.hotkeys,
    customAccent: resetAccent || accent != null
        ? null
        : customAccent ?? this.customAccent,
    backgroundColor: resetBackground
        ? null
        : backgroundColor ?? this.backgroundColor,
    surfaceColor: resetSurface ? null : surfaceColor ?? this.surfaceColor,
    canvasPattern: canvasPattern ?? this.canvasPattern,
    glass: glass ?? this.glass,
    sidebarBlur: sidebarBlur ?? this.sidebarBlur,
    dock: dock ?? this.dock,
    textScale: systemTextScale ? null : textScale ?? this.textScale,
  );

  factory AppPreferences.fromJson(Object? json) {
    if (json is! Map) return const AppPreferences();
    return AppPreferences(
      accent:
          AccentChoice.values
              .where((value) => value.name == json['accent'])
              .firstOrNull ??
          AccentChoice.blue,
      font:
          InterfaceFont.values
              .where((value) => value.name == json['font'])
              .firstOrNull ??
          InterfaceFont.manrope,
      closeToTray: json['closeToTray'] != false,
      startInTray: json['startInTray'] == true,
      autoConnect: json['autoConnect'] == true,
      runAsAdmin: json['runAsAdmin'] != false,
      pingOptions: json['pingOptions'] == null
          ? null
          : CoreOptions.fromJson(json['pingOptions']),
      language:
          AppLanguage.values
              .where((value) => value.name == json['language'])
              .firstOrNull ??
          AppLanguage.russian,
      tabMotion:
          TabMotion.values
              .where((value) => value.name == json['tabMotion'])
              .firstOrNull ??
          TabMotion.fade,
      installedFont: json['installedFont'] is String
          ? json['installedFont'] as String
          : '',
      hotkeys: {
        if (json['hotkeys'] case final Map bindings)
          for (final action in AppHotkey.values)
            if (bindings.containsKey(action.name))
              action: KeyBinding.decode(bindings[action.name]),
      },
      customAccent: _readColor(json['customAccent']),
      backgroundColor: _readColor(json['backgroundColor']),
      surfaceColor: _readColor(json['surfaceColor']),
      canvasPattern:
          CanvasPattern.values
              .where((value) => value.name == json['canvasPattern'])
              .firstOrNull ??
          CanvasPattern.dots,
      glass:
          GlassLevel.values
              .where((value) => value.name == json['glass'])
              .firstOrNull ??
          GlassLevel.standard,
      sidebarBlur: json['sidebarBlur'] == true,
      dock:
          DockPlacement.values
              .where((value) => value.name == json['dock'])
              .firstOrNull ??
          DockPlacement.floating,
      textScale: json['textScale'] is num
          ? (json['textScale'] as num).clamp(.85, 1.50).toDouble()
          : null,
    );
  }

  Map<String, Object> toJson() => {
    'accent': accent.name,
    'font': font.name,
    'closeToTray': closeToTray,
    'startInTray': startInTray,
    'autoConnect': autoConnect,
    'runAsAdmin': runAsAdmin,
    'pingOptions': ?pingOptions?.toJson(),
    'language': language.name,
    'tabMotion': tabMotion.name,
    'installedFont': installedFont,
    'hotkeys': {
      for (final entry in hotkeys.entries)
        entry.key.name: entry.value?.toJson(),
    },
    'customAccent': ?customAccent?.toARGB32(),
    'backgroundColor': ?backgroundColor?.toARGB32(),
    'surfaceColor': ?surfaceColor?.toARGB32(),
    'canvasPattern': canvasPattern.name,
    'glass': glass.name,
    'sidebarBlur': sidebarBlur,
    'dock': dock.name,
    'textScale': ?textScale,
  };

  static Color? _readColor(Object? value) =>
      value is int && value >= 0 && value <= 0xFFFFFFFF
      ? Color(value).withValues(alpha: 1)
      : null;
}

abstract final class WindowsTray {
  static const channel = MethodChannel('vrout/tray');
}
