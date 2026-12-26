import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'app_preferences.dart';
import 'app_tools.dart';
import 'github_updates.dart';
import 'theme.dart';
import 'theme_settings.dart';
import 'windows_network.dart';
import 'vrout_dialog.dart';

enum ToolPage {
  core('Настройки ядра', 'Core settings', Icons.memory_outlined),
  dns('Перехват DNS', 'DNS interception', Icons.dns_outlined),
  language('Язык', 'Language', Icons.language_rounded),
  theme('Тема', 'Theme', Icons.palette_outlined),
  shortcuts('Горячие клавиши', 'Keyboard shortcuts', Icons.keyboard_outlined),
  general('Общие', 'General', Icons.settings_outlined),
  geobases('Геобазы', 'Geodata', Icons.public_outlined),
  about('О приложении', 'About', Icons.info_outline_rounded);

  const ToolPage(this.russian, this.english, this.icon);
  final String russian, english;
  final IconData icon;

  String label(BuildContext context) => uiText(context, russian, english);
}

extension UpdateComponentLabel on UpdateComponent {
  String localized(BuildContext context) => switch (this) {
    UpdateComponent.app => 'VRout',
    UpdateComponent.core => uiText(context, 'Ядро', 'Core'),
    UpdateComponent.rules => uiText(context, 'Правила', 'Routing rules'),
  };
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.page,
    required this.onOpen,
    required this.preferences,
    required this.onChange,
    required this.core,
    required this.geobases,
    required this.versions,
    required this.availableVersions,
    required this.checking,
    required this.onUpdate,
  });

  final ToolPage? page;
  final ValueChanged<ToolPage?> onOpen;
  final AppPreferences preferences;
  final ValueChanged<AppPreferences> onChange;
  final Widget core, geobases;
  final Map<UpdateComponent, String> versions, availableVersions;
  final Set<UpdateComponent> checking;
  final ValueChanged<UpdateComponent> onUpdate;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (page == null)
        Text(
          uiText(context, 'Инструменты', 'Tools'),
          style: Theme.of(context).textTheme.headlineMedium,
        )
      else
        Row(
          children: [
            IconButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: () =>
                  onOpen(page == ToolPage.dns ? ToolPage.core : null),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                page!.label(context),
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
          ],
        ),
      const SizedBox(height: 24),
      switch (page) {
        null => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _group(
              uiText(context, 'Технические настройки', 'Technical settings'),
              [_row(context, ToolPage.core, 'mihomo')],
            ),
            const SizedBox(height: 23),
            _group(uiText(context, 'Настройки', 'Settings'), [
              _row(context, ToolPage.language, preferences.language.label),
              _row(context, ToolPage.theme, preferences.fontFamily),
              _row(context, ToolPage.shortcuts),
              _row(context, ToolPage.general),
              _row(context, ToolPage.geobases),
            ]),
            const SizedBox(height: 23),
            _group(uiText(context, 'Другое', 'Other'), [
              _row(context, ToolPage.about),
            ]),
          ],
        ),
        ToolPage.core => core,
        ToolPage.dns => core,
        ToolPage.language => _group(null, [
          for (final language in AppLanguage.values)
            _choice(
              language.label,
              language == preferences.language,
              () => onChange(preferences.copyWith(language: language)),
            ),
        ]),
        ToolPage.theme => _theme(context),
        ToolPage.shortcuts => _shortcuts(context),
        ToolPage.geobases => geobases,
        ToolPage.general => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SystemTools(preferences: preferences, onChange: onChange),
            const SizedBox(height: 27),
            core,
          ],
        ),
        ToolPage.about => _about(context),
      },
    ],
  );

  Widget _about(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1000),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const VroutMark(),
          const SizedBox(height: 10),
          Text(
            'VRout',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          Text(
            uiText(context, 'Клиент маршрутизации', 'Routing client'),
            textAlign: TextAlign.center,
            style: caption,
          ),
          const SizedBox(height: 32),
          _group(uiText(context, 'GitHub проекта', 'Project GitHub'), [
            for (final component in UpdateComponent.values)
              SettingsRow(
                title: component.localized(context),
                icon: switch (component) {
                  UpdateComponent.app => Icons.alt_route_rounded,
                  UpdateComponent.core => Icons.memory_outlined,
                  UpdateComponent.rules => Icons.rule_rounded,
                },
                value: versions[component] ?? '—',
                onTap: () => _openLink(
                  context,
                  'https://github.com/${component.owner}/${component.repo}',
                ),
                trailing: _updateButton(context, component),
              ),
          ]),
          const SizedBox(height: 26),
          _group(uiText(context, 'Ещё', 'More'), [
            SettingsRow(
              icon: Icons.shield_outlined,
              title: uiText(
                context,
                'VPN разработчика проекта',
                'Project developer’s VPN',
              ),
              value: '@VexusVpn3bot',
              trailing: const Icon(Icons.open_in_new_rounded, size: 17),
              onTap: () => _openLink(context, 'https://t.me/VexusVpn3bot'),
            ),
          ]),
        ],
      ),
    ),
  );

  Widget _updateButton(BuildContext context, UpdateComponent component) {
    final pending = checking.contains(component);
    final label = pending
        ? uiText(context, 'Проверяем…', 'Checking…')
        : uiText(context, 'Проверить обновление', 'Check for updates');
    final color = availableVersions.containsKey(component)
        ? Palette.yellow
        : null;
    final action = checking.isEmpty ? () => onUpdate(component) : null;
    if (MediaQuery.sizeOf(context).width < 700) {
      return IconButton(
        tooltip: label,
        onPressed: action,
        color: color,
        icon: pending
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.refresh_rounded),
      );
    }
    return OutlinedButton(
      onPressed: action,
      style: color == null
          ? null
          : OutlinedButton.styleFrom(foregroundColor: color),
      child: Text(label),
    );
  }

  Future<void> _openLink(BuildContext context, String url) async {
    try {
      await WindowsNetwork.openUrl(url);
    } on PlatformException {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              uiText(
                context,
                'Не удалось открыть ссылку.',
                'Could not open the link.',
              ),
            ),
          ),
        );
      }
    }
  }

  Widget _row(BuildContext context, ToolPage target, [String? value]) =>
      SettingsRow(
        icon: target.icon,
        title: target.label(context),
        value: value,
        trailing: const Icon(Icons.chevron_right_rounded, size: 20),
        onTap: () => onOpen(target),
      );

  Widget _theme(BuildContext context) => ThemeSettings(
    preferences: preferences,
    onChange: onChange,
    onPickFont: () async {
      final picked = await showVroutDialog<String>(
        context: context,
        builder: (_) => _FontPicker(current: preferences.fontFamily),
      );
      if (picked != null && context.mounted) {
        onChange(
          preferences.copyWith(
            font: InterfaceFont.manrope,
            installedFont: picked,
          ),
        );
      }
    },
  );

  Widget _shortcuts(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        uiText(
          context,
          'Сочетания работают в активном окне vrout.',
          'Shortcuts work while vrout is focused.',
        ),
        style: caption,
      ),
      const SizedBox(height: 12),
      _group(null, [
        for (final action in AppHotkey.values)
          SettingsRow(
            icon: Icons.keyboard_outlined,
            title: uiText(context, action.russian, action.english),
            value:
                preferences.binding(action)?.label ??
                uiText(context, 'Не назначено', 'Unassigned'),
            trailing: const Icon(Icons.edit_outlined, size: 19),
            onTap: () async {
              final result = await showVroutDialog<({KeyBinding? binding})>(
                context: context,
                builder: (_) =>
                    _ShortcutCapture(action: action, preferences: preferences),
              );
              if (result != null && context.mounted) {
                onChange(
                  preferences.copyWith(
                    hotkeys: {...preferences.hotkeys, action: result.binding},
                  ),
                );
              }
            },
          ),
      ]),
      const SizedBox(height: 8),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          onPressed: preferences.hotkeys.isEmpty
              ? null
              : () => onChange(preferences.copyWith(hotkeys: const {})),
          child: Text(uiText(context, 'Сбросить сочетания', 'Reset shortcuts')),
        ),
      ),
    ],
  );
}

Widget _choice(String title, bool selected, VoidCallback onTap) => SettingsRow(
  title: title,
  selected: selected,
  trailing: selected ? const Icon(Icons.check_rounded, size: 20) : null,
  onTap: onTap,
);

Widget _group(String? heading, List<Widget> children) =>
    SettingsGroup(heading: heading, children: children);

class _FontPicker extends StatefulWidget {
  const _FontPicker({required this.current});
  final String current;
  @override
  State<_FontPicker> createState() => _FontPickerState();
}

class _FontPickerState extends State<_FontPicker> {
  final fonts = <String>{for (final font in InterfaceFont.values) font.family};
  String filter = '';

  @override
  void initState() {
    super.initState();
    fonts.add(widget.current);
    loadFonts();
  }

  Future<void> loadFonts() async {
    try {
      final installed = await const MethodChannel('vrout/window')
          .invokeListMethod<String>('systemFonts');
      if (mounted && installed != null) setState(() => fonts.addAll(installed));
    } on PlatformException {
      // The bundled family remains available.
    } on MissingPluginException {
      // Widget tests do not host the Windows font API.
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible =
        fonts.where((font) => font.toLowerCase().contains(filter)).toList()
          ..sort(
            (left, right) => left.toLowerCase().compareTo(right.toLowerCase()),
          );
    return VroutDialog(
      icon: Icons.text_fields_rounded,
      scrollBody: false,
      title: Text(uiText(context, 'Шрифт интерфейса', 'Interface font')),
      content: SizedBox(
        width: 400,
        height: 360,
        child: Column(
          children: [
            TextField(
              autofocus: true,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: uiText(context, 'Поиск шрифта', 'Search fonts'),
              ),
              onChanged: (value) =>
                  setState(() => filter = value.trim().toLowerCase()),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                itemCount: visible.length + 1,
                itemBuilder: (_, index) {
                  if (index == 0) {
                    return ListTile(
                      title: Text(
                        uiText(
                          context,
                          'По умолчанию · Manrope',
                          'Default · Manrope',
                        ),
                      ),
                      onTap: () => Navigator.pop(context, ''),
                    );
                  }
                  final family = visible[index - 1];
                  return ListTile(
                    title: Text(family, style: TextStyle(fontFamily: family)),
                    selected: family == widget.current,
                    trailing: family == widget.current
                        ? const Icon(Icons.check_rounded)
                        : null,
                    onTap: () => Navigator.pop(context, family),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
      ],
    );
  }
}

class _ShortcutCapture extends StatefulWidget {
  const _ShortcutCapture({required this.action, required this.preferences});
  final AppHotkey action;
  final AppPreferences preferences;
  @override
  State<_ShortcutCapture> createState() => _ShortcutCaptureState();
}

class _ShortcutCaptureState extends State<_ShortcutCapture> {
  KeyBinding? binding;
  bool duplicate = false;
  static final _valid = RegExp(
    r'^(?:[a-z0-9]|f(?:[1-9]|1[0-2]))$',
    caseSensitive: false,
  );

  KeyEventResult readKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (!_valid.hasMatch(event.logicalKey.keyLabel) ||
        !(keys.isControlPressed || keys.isAltPressed)) {
      return KeyEventResult.ignored;
    }
    final next = KeyBinding(
      event.logicalKey,
      ctrl: keys.isControlPressed,
      alt: keys.isAltPressed,
      shift: keys.isShiftPressed,
    );
    setState(() {
      binding = next;
      duplicate = AppHotkey.values.any(
        (action) =>
            action != widget.action &&
            widget.preferences.binding(action)?.activator == next.activator,
      );
    });
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => VroutDialog(
    icon: Icons.keyboard_outlined,
    title: Text(uiText(context, widget.action.russian, widget.action.english)),
    content: Focus(
      autofocus: true,
      onKeyEvent: readKey,
      child: Text(
        duplicate
            ? uiText(
                context,
                'Сочетание уже назначено.',
                'This shortcut is already assigned.',
              )
            : binding?.label ??
                  uiText(
                    context,
                    'Нажмите Ctrl или Alt и букву, цифру либо F1–F12.',
                    'Press Ctrl or Alt and a letter, digit, or F1–F12.',
                  ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, (binding: null as KeyBinding?)),
        child: Text(uiText(context, 'Удалить сочетание', 'Remove shortcut')),
      ),
      FilledButton(
        onPressed: binding == null || duplicate
            ? null
            : () => Navigator.pop(context, (binding: binding)),
        child: Text(uiText(context, 'Сохранить', 'Save')),
      ),
    ],
  );
}
