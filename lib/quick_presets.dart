import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'glass_select.dart';

import 'routing.dart';
import 'theme.dart';
import 'vrout_dialog.dart';

enum QuickPreset {
  full('Весь трафик через VPN', 'VPN для всего трафика и DNS.'),
  split(
    'Умный обход (РФ напрямую)',
    'Домены .ru, .рф и выбранные российские сервисы открываются напрямую.',
  ),
  games(
    'Игры и Discord (TUN)',
    'Discord и выбранные сервисы через VPN. Остальной трафик идёт напрямую.',
  );

  const QuickPreset(this.label, this.description);
  final String label, description;

  Routing apply(Routing current, RouteTarget vpn) {
    RouteRule domain(String value, RouteTarget target, [String? label]) =>
        RouteRule(
          'quick-$value',
          label ?? value,
          RuleKind.suffix,
          value,
          target,
        );
    final rules = switch (this) {
      QuickPreset.full => <RouteRule>[],
      QuickPreset.split => [
        domain('ru', RouteTarget.direct, 'Домены .ru'),
        domain('xn--p1ai', RouteTarget.direct, 'Домены .рф'),
        for (final site in ['yandex.com', 'vk.com', 'tbank.ru', 'sberbank.ru'])
          domain(site, RouteTarget.direct),
      ],
      QuickPreset.games => [
        RouteRule(
          'quick-discord-process',
          'Discord',
          RuleKind.process,
          'Discord.exe',
          vpn,
        ),
        for (final site in [
          'discord.com',
          'discord.gg',
          'discordapp.com',
          'discordapp.net',
          'youtube.com',
          'googlevideo.com',
          'ytimg.com',
        ])
          domain(site, vpn),
      ],
    };
    return current.copyWith(
      rules: rules,
      placed: [vpn],
      fallback: this == QuickPreset.games ? RouteTarget.direct : vpn,
      dns: current.dns.withTarget(vpn),
      tun: Platform.isWindows,
    );
  }
}

class QuickPresetDialog extends StatefulWidget {
  const QuickPresetDialog({super.key, required this.routing});
  final Routing routing;

  @override
  State<QuickPresetDialog> createState() => _QuickPresetDialogState();
}

class _QuickPresetDialogState extends State<QuickPresetDialog> {
  QuickPreset preset = QuickPreset.full;
  String? target;

  @override
  Widget build(BuildContext context) => VroutDialog(
    icon: Icons.bolt_rounded,
    title: const Text('Быстрый пресет'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GlassSelect<QuickPreset>(
          initialValue: preset,
          decoration: const InputDecoration(labelText: 'Сценарий'),
          items: [
            for (final mode in QuickPreset.values)
              if (Platform.isWindows || mode != QuickPreset.games)
                DropdownMenuItem(value: mode, child: Text(mode.label)),
          ],
          onChanged: (value) => setState(() => preset = value ?? preset),
        ),
        const SizedBox(height: 8),
        Text(preset.description, style: caption),
        const SizedBox(height: 16),
        GlassSelect<String>(
          initialValue: target,
          decoration: const InputDecoration(labelText: 'Сервер VPN'),
          items: [
            for (final profile in widget.routing.profiles)
              for (final name in profile.nodes.map((node) => node.name).toSet())
                DropdownMenuItem(
                  value: RouteTarget('VPN', profile.id, name).key,
                  child: Text(
                    '${profile.displayName} · $name',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
          ],
          onChanged: (value) => setState(() => target = value),
        ),
        const SizedBox(height: 12),
        const Text(
          'Пресет заменит правила и выходы выбранной конфигурации.',
          style: caption,
        ),
        if (Platform.isWindows && !widget.routing.tun)
          const Text('Сценарий включает TUN.', style: caption),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Отмена'),
      ),
      FilledButton(
        onPressed: target == null
            ? null
            : () => Navigator.pop(
                context,
                preset.apply(widget.routing, RouteTarget.fromKey(target!)),
              ),
        child: const Text('Применить пресет'),
      ),
    ],
  );
}
