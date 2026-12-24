import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'app_preferences.dart';
import 'network_check.dart';
import 'routing.dart';
import 'theme.dart';
import 'theme_settings.dart';
import 'vrout_dialog.dart';

class SystemTools extends StatefulWidget {
  const SystemTools({
    super.key,
    required this.preferences,
    required this.onChange,
  });
  final AppPreferences preferences;
  final ValueChanged<AppPreferences> onChange;
  @override
  State<SystemTools> createState() => _SystemToolsState();
}

class _SystemToolsState extends State<SystemTools> {
  bool? autostart;
  bool updating = false;
  @override
  void initState() {
    super.initState();
    if (Platform.isWindows) loadAutostart();
  }

  Future<void> loadAutostart() async {
    try {
      final value = await WindowsTray.channel.invokeMethod<bool>(
        'getAutostart',
      );
      if (mounted) setState(() => autostart = value);
    } on PlatformException {
      // The control remains unavailable when Windows rejects the query.
    } on MissingPluginException {
      // Native controls are unavailable in widget tests.
    }
  }

  Future<void> setAutostart(bool value) async {
    setState(() => updating = true);
    try {
      await WindowsTray.channel.invokeMethod<void>('setAutostart', value);
      if (mounted) setState(() => autostart = value);
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Не удалось изменить автозапуск Windows.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => updating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preferences = widget.preferences;
    return SettingsGroup(
      heading: uiText(context, 'Запуск и работа', 'Startup and background'),
      children: [
        if (Platform.isWindows) ...[
          _switch(
            'Сворачивать в трей при выходе',
            'Close to tray',
            preferences.closeToTray,
            (value) =>
                widget.onChange(preferences.copyWith(closeToTray: value)),
          ),
          _switch(
            'Запускать с системой',
            'Start with Windows',
            autostart ?? false,
            autostart == null || updating ? null : setAutostart,
          ),
          _switch(
            'Запускать в трее',
            'Start in the tray',
            preferences.startInTray,
            (value) =>
                widget.onChange(preferences.copyWith(startInTray: value)),
          ),
        ],
        _switch(
          'Активировать прокси при запуске',
          'Connect on launch',
          preferences.autoConnect,
          (value) => widget.onChange(preferences.copyWith(autoConnect: value)),
        ),
        if (Platform.isWindows)
          _switch(
            'Запускать от имени администратора',
            'Run as administrator',
            preferences.runAsAdmin,
            (value) => widget.onChange(preferences.copyWith(runAsAdmin: value)),
          ),
      ],
    );
  }

  Widget _switch(
    String russian,
    String english,
    bool enabled,
    ValueChanged<bool>? change,
  ) => SettingsRow(
    title: uiText(context, russian, english),
    onTap: change == null ? null : () => change(!enabled),
    trailing: Switch(value: enabled, onChanged: change),
  );
}

class NetworkTools extends StatefulWidget {
  const NetworkTools({super.key, required this.activeRouting});
  final Routing? activeRouting;
  @override
  State<NetworkTools> createState() => _NetworkToolsState();
}

class _NetworkToolsState extends State<NetworkTools> {
  bool checking = false;
  NetworkCheck? result;
  Future<void> checkNetwork() async {
    setState(() {
      checking = true;
      result = null;
    });
    final details = await NetworkCheck.run(widget.activeRouting);
    if (mounted) {
      setState(() {
        checking = false;
        result = details;
      });
    }
  }

  @override
  Widget build(BuildContext context) => VroutDialog(
    icon: Icons.public_rounded,
    title: const Text('Проверка внешнего IP и утечек'),
    description:
        'Внешние IPv4 и IPv6 через ipify и DNS-резолвер, который видит Akamai.',
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (result case final data?) ...[
          const SizedBox(height: 12),
          Text(data.route, style: fieldLabel),
          const SizedBox(height: 6),
          SelectableText(
            [
              'IPv4   ${_ip(data.ipv4)}',
              'IPv6   ${_ip(data.ipv6)}',
              'DNS Windows   ${data.resolver ?? 'Нет ответа'}',
              if (data.subnet != null)
                'Клиентская подсеть видна DNS-сервису   ${data.subnet}',
            ].join('\n'),
            style: mono,
          ),
        ],
      ],
    ),
    actions: [
      FilledButton.icon(
        onPressed: checking ? null : checkNetwork,
        icon: const Icon(Icons.radar_rounded),
        label: Text(checking ? 'Проверяется…' : 'Проверить IP'),
      ),
    ],
  );
  String _ip((String, int)? value) =>
      value == null ? 'Нет ответа' : '${value.$1} · ${value.$2} мс';
}
