import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'byte_format.dart';
import 'editor.dart';
import 'github_updates.dart';
import 'routing.dart';
import 'theme.dart';

enum Section {
  panel('Панель', Icons.grid_view_rounded),
  rules('Свои правила', Icons.rule_rounded),
  stats('Статистика', Icons.query_stats_rounded),
  profiles('Профили', Icons.description_outlined),
  tools('Инструменты', Icons.work_outline_rounded);

  const Section(this.label, this.icon);
  final String label;
  final IconData icon;
}

Widget surface(Widget child, {EdgeInsets padding = const EdgeInsets.all(19)}) =>
    Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Palette.border),
      ),
      child: child,
    );

Widget headline(String title, String subtitle, [Widget? action]) =>
    LayoutBuilder(
      builder: (context, bounds) {
        final text = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 32,
                letterSpacing: -.5,
                height: 1.2,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(subtitle, style: caption.copyWith(fontSize: 14)),
          ],
        );
        if (action == null) return text;
        if (bounds.maxWidth < 650) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [text, const SizedBox(height: 14), action],
          );
        }
        return Row(
          children: [
            Expanded(child: text),
            const SizedBox(width: 14),
            action,
          ],
        );
      },
    );

class Sidebar extends StatelessWidget {
  const Sidebar({
    super.key,
    required this.compact,
    required this.section,
    required this.onNavigate,
    required this.onCollapse,
    required this.connection,
    required this.running,
    required this.versions,
    required this.newVersions,
    required this.onUpdate,
  });
  final bool compact, running;
  final Section section;
  final ValueChanged<Section> onNavigate;
  final VoidCallback? onCollapse;
  final Widget connection;
  final Map<UpdateComponent, String> versions, newVersions;
  final ValueChanged<UpdateComponent> onUpdate;

  @override
  Widget build(BuildContext context) => Container(
    width: compact ? 62 : 213,
    decoration: const BoxDecoration(
      color: Palette.sidebar,
      border: BorderDirectional(end: BorderSide(color: Palette.border)),
    ),
    child: Stack(
      fit: StackFit.expand,
      children: [
        LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        10,
                        0,
                        10,
                        9,
                      ),
                      child: connection,
                    ),
                    for (final item in Section.values)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 2, 8, 2),
                        child: Tooltip(
                          message: item.label,
                          child: Material(
                            color: section == item
                                ? Palette.accentWash
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(11),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => onNavigate(item),
                              child: SizedBox(
                                height: 43,
                                child: Stack(
                                  alignment: AlignmentDirectional.centerStart,
                                  children: [
                                    if (section == item)
                                      PositionedDirectional(
                                        start: 0,
                                        child: Container(
                                          width: 3,
                                          height: 18,
                                          decoration: BoxDecoration(
                                            color: Palette.accent,
                                            borderRadius: BorderRadius.circular(
                                              3,
                                            ),
                                          ),
                                        ),
                                      ),
                                    Row(
                                      mainAxisAlignment: compact
                                          ? MainAxisAlignment.center
                                          : MainAxisAlignment.start,
                                      children: [
                                        if (!compact) const SizedBox(width: 12),
                                        Icon(
                                          item.icon,
                                          color: section == item
                                              ? Palette.accent
                                              : Palette.muted,
                                          size: 21,
                                        ),
                                        if (!compact) ...[
                                          const SizedBox(width: 11),
                                          Flexible(
                                            child: Text(
                                              item.label,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 14,
                                                color: section == item
                                                    ? Palette.text
                                                    : Palette.muted,
                                                fontWeight: section == item
                                                    ? FontWeight.w700
                                                    : FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    const Spacer(),
                    for (final component in UpdateComponent.values)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 5, 10, 0),
                        child: _VersionCard(
                          component: component,
                          version: versions[component] ?? '—',
                          available: newVersions[component],
                          running: component == UpdateComponent.core && running,
                          compact: compact,
                          onTap: () => onUpdate(component),
                        ),
                      ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (onCollapse != null)
          PositionedDirectional(
            end: 0,
            top: 0,
            bottom: 0,
            width: 8,
            child: Tooltip(
              message: compact ? 'Развернуть меню' : 'Свернуть меню',
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: const ValueKey('sidebar-edge'),
                  mouseCursor: SystemMouseCursors.resizeLeftRight,
                  onTap: onCollapse,
                  hoverColor: Palette.accent.withValues(alpha: .16),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _VersionCard extends StatelessWidget {
  const _VersionCard({
    required this.component,
    required this.version,
    required this.available,
    required this.running,
    required this.compact,
    required this.onTap,
  });

  final UpdateComponent component;
  final String version;
  final String? available;
  final bool running, compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = available != null ? Palette.yellow : Palette.muted;
    final icon = switch (component) {
      UpdateComponent.app => Icons.alt_route_rounded,
      UpdateComponent.core => Icons.memory_rounded,
      UpdateComponent.rules => Icons.library_books_outlined,
    };
    return Tooltip(
      message:
          '${component.label} · $version${available == null ? '' : ' · Доступна $available'}',
      child: Material(
        color: available == null ? Palette.surface : Palette.yellowWash,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(11),
          side: BorderSide(
            color: available == null ? Palette.border : Palette.yellow,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 4 : 9,
              vertical: 6,
            ),
            child: Row(
              mainAxisAlignment: compact
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                IconTile(
                  icon,
                  accent,
                  available == null ? Palette.hover : Palette.yellowWash,
                  size: 29,
                ),
                if (!compact) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          component.label,
                          style: fieldLabel,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          version,
                          style: caption.copyWith(color: accent, fontSize: 12),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (available != null)
                    const Icon(
                      Icons.system_update_alt_rounded,
                      color: Palette.yellow,
                      size: 17,
                    )
                  else if (component == UpdateComponent.core)
                    StatusDot(running ? Palette.green : Palette.muted),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class RulesPage extends StatelessWidget {
  const RulesPage({
    super.key,
    required this.presets,
    required this.onAdd,
    required this.onEdit,
    required this.onRemove,
  });

  final List<RulePreset> presets;
  final VoidCallback onAdd;
  final ValueChanged<RulePreset> onEdit, onRemove;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      headline(
        'Свои правила',
        'Сохраните IP-адреса, домены и процессы и выберите правило на схеме.',
        FilledButton.icon(
          onPressed: onAdd,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Создать правило'),
        ),
      ),
      const SizedBox(height: 22),
      if (presets.isEmpty)
        surface(const Text('Сохранённых правил пока нет.', style: caption)),
      for (final preset in presets)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: surface(
            ListTile(
              leading: const IconTile(
                Icons.rule_rounded,
                Palette.accent,
                Palette.accentWash,
              ),
              title: Text(
                preset.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                [
                  if (preset.ips.isNotEmpty) 'IP · ${preset.ips.length}',
                  if (preset.domains.isNotEmpty)
                    'Домены · ${preset.domains.length}',
                  if (preset.processes.isNotEmpty)
                    'Процессы · ${preset.processes.length}',
                ].join('   '),
                style: caption,
              ),
              onTap: () => onEdit(preset),
              trailing: IconButton(
                tooltip: 'Удалить ${preset.name}',
                onPressed: () => onRemove(preset),
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          ),
        ),
    ],
  );
}

class ProfilesPage extends StatelessWidget {
  const ProfilesPage({
    super.key,
    required this.profiles,
    required this.importing,
    required this.onAdd,
    required this.onUpdate,
    required this.onEdit,
    required this.onRemove,
  });
  final List<Subscription> profiles;
  final bool importing;
  final VoidCallback onAdd;
  final ValueChanged<Subscription> onUpdate, onEdit, onRemove;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      headline(
        'Профили',
        'Добавьте ссылку на VPN-подписку.',
        FilledButton.icon(
          onPressed: importing ? null : onAdd,
          icon: const Icon(Icons.add_rounded),
          label: Text(importing ? 'Загрузка…' : 'Добавить подписку'),
        ),
      ),
      const SizedBox(height: 22),
      if (profiles.isEmpty)
        surface(
          const Detail(
            icon: Icons.description_outlined,
            title: 'Нет подписок',
            children: [
              Text(
                'Поддерживаются Clash YAML, списки URI и подписки в Base64.',
                style: caption,
              ),
            ],
          ),
        ),
      if (profiles.isNotEmpty)
        LayoutBuilder(
          builder: (context, bounds) {
            const gap = 16.0;
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final minCardWidth = 256 + 56 * (scale - 1).clamp(0, 1);
            final columns = ((bounds.maxWidth + gap) / (minCardWidth + gap))
                .floor()
                .clamp(1, 3);
            final width = (bounds.maxWidth - gap * (columns - 1)) / columns;
            return Column(
              children: [
                for (var start = 0; start < profiles.length; start += columns)
                  Padding(
                    padding: EdgeInsets.only(top: start == 0 ? 0 : gap),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (
                            var index = start;
                            index < profiles.length && index < start + columns;
                            index++
                          )
                            Padding(
                              padding: EdgeInsetsDirectional.only(
                                end:
                                    index + 1 < profiles.length &&
                                        index + 1 < start + columns
                                    ? gap
                                    : 0,
                              ),
                              child: SizedBox(
                                width: width,
                                child: _SubscriptionCard(
                                  key: ValueKey(profiles[index].id),
                                  profile: profiles[index],
                                  importing: importing,
                                  onUpdate: () => onUpdate(profiles[index]),
                                  onEdit: () => onEdit(profiles[index]),
                                  onRemove: () => onRemove(profiles[index]),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
    ],
  );
}

enum _SubscriptionAction { refresh, edit, remove }

class _SubscriptionCard extends StatelessWidget {
  const _SubscriptionCard({
    super.key,
    required this.profile,
    required this.importing,
    required this.onUpdate,
    required this.onEdit,
    required this.onRemove,
  });

  final Subscription profile;
  final bool importing;
  final VoidCallback onUpdate, onEdit, onRemove;

  @override
  Widget build(BuildContext context) {
    final metadata = profile.metadata;
    final used = metadata.usedBytes;
    final total = metadata.totalBytes;
    final progress = used != null && total != null && total > 0
        ? (used / total).clamp(0.0, 1.0)
        : null;
    final expiry = metadata.expiresAt?.toLocal();
    final expired = expiry?.isBefore(DateTime.now()) ?? false;
    final date = expiry == null
        ? 'Не указана'
        : '${expiry.day.toString().padLeft(2, '0')}.'
              '${expiry.month.toString().padLeft(2, '0')}.${expiry.year}';
    final traffic = switch (total) {
      0 => used == null ? 'Без лимита' : '${formatBytes(used)} · Без лимита',
      null => used == null ? 'Нет данных' : formatBytes(used),
      _ => '${formatBytes(used)} / ${formatBytes(total)}',
    };
    return surface(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const IconTile(
                Icons.description_outlined,
                Palette.accent,
                Palette.accentWash,
                size: 40,
              ),
              PopupMenuButton<_SubscriptionAction>(
                tooltip: 'Действия с подпиской',
                enabled: !importing,
                icon: const Icon(Icons.more_horiz_rounded),
                onSelected: (action) => switch (action) {
                  _SubscriptionAction.refresh => onUpdate(),
                  _SubscriptionAction.edit => onEdit(),
                  _SubscriptionAction.remove => onRemove(),
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: _SubscriptionAction.refresh,
                    child: Text('Обновить'),
                  ),
                  PopupMenuItem(
                    value: _SubscriptionAction.edit,
                    child: Text('Изменить подписку'),
                  ),
                  PopupMenuItem(
                    value: _SubscriptionAction.remove,
                    child: Text('Удалить'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            profile.displayName,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            [
              if (profile.customName.isNotEmpty &&
                  metadata.title != null &&
                  metadata.title != profile.customName)
                metadata.title!,
              'Серверов: ${profile.nodes.length}',
            ].join(' · '),
            style: caption,
          ),
          if (metadata.description case final description?) ...[
            const SizedBox(height: 12),
            Text(description, style: caption.copyWith(color: Palette.text)),
          ],
          const Spacer(),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Palette.canvas,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Трафик', style: caption),
                const SizedBox(height: 3),
                Text(
                  traffic,
                  style: mono.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                ExcludeSemantics(
                  excluding: progress == null,
                  child: LinearProgressIndicator(
                    value: progress ?? 0,
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(4),
                    backgroundColor: Palette.hover,
                    color: progress == 1 ? Palette.yellow : Palette.accent,
                    semanticsLabel: 'Использовано трафика',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.calendar_today_outlined,
                size: 16,
                color: expired ? Palette.red : Palette.muted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  expired ? 'Истекла $date' : 'Дата истечения: $date',
                  style: expired
                      ? caption.copyWith(color: Palette.red)
                      : caption,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class SubscriptionDialog extends StatefulWidget {
  const SubscriptionDialog({super.key, this.profile});
  final Subscription? profile;

  @override
  State<SubscriptionDialog> createState() => _SubscriptionDialogState();
}

class _SubscriptionDialogState extends State<SubscriptionDialog> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.profile?.customName);
  late final url = TextEditingController(text: widget.profile?.url);
  late final userAgent = TextEditingController(
    text: widget.profile?.userAgent ?? defaultSubscriptionUserAgent,
  );
  late bool sendHwid = widget.profile?.sendHwid ?? false;

  @override
  void dispose() {
    name.dispose();
    url.dispose();
    userAgent.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.profile == null ? 'Новая подписка' : 'Настройки подписки',
    ),
    content: SizedBox(
      width: 410,
      child: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: name,
                decoration: InputDecoration(
                  labelText: 'Своё название (необязательно)',
                  hintText:
                      widget.profile?.metadata.title ??
                      'Название от провайдера',
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: url,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Ссылка подписки',
                  hintText: 'https://…',
                ),
                validator: (value) {
                  final uri = Uri.tryParse(value!.trim());
                  return uri != null &&
                          ['http', 'https'].contains(uri.scheme) &&
                          uri.host.isNotEmpty
                      ? null
                      : 'Введите ссылку HTTP или HTTPS.';
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: userAgent,
                decoration: const InputDecoration(
                  labelText: 'User-Agent',
                  hintText: defaultSubscriptionUserAgent,
                ),
                validator: (value) {
                  final ua = value ?? '';
                  return ua.length > 256 || RegExp(r'[^\x20-\x7e]').hasMatch(ua)
                      ? 'Введите до 256 печатных ASCII-символов.'
                      : null;
                },
              ),
              const SizedBox(height: 10),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Передавать HWID'),
                subtitle: const Text(
                  'Отправляет идентификатор, имя устройства и сведения об ОС серверу подписки.',
                ),
                value: sendHwid,
                onChanged: (value) => setState(() => sendHwid = value ?? false),
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Отмена'),
      ),
      FilledButton(
        onPressed: () {
          if (form.currentState!.validate()) {
            Navigator.pop(context, (
              name: name.text.trim(),
              url: url.text.trim(),
              userAgent: userAgent.text.trim().isEmpty
                  ? defaultSubscriptionUserAgent
                  : userAgent.text.trim(),
              sendHwid: sendHwid,
            ));
          }
        },
        child: Text(
          widget.profile == null ? 'Импортировать' : 'Сохранить и обновить',
        ),
      ),
    ],
  );
}

class CoreTools extends StatefulWidget {
  const CoreTools({super.key, required this.routing, required this.onSave});
  final Routing routing;
  final ValueChanged<Routing> onSave;

  @override
  State<CoreTools> createState() => _CoreToolsState();
}

class _CoreToolsState extends State<CoreTools> {
  final form = GlobalKey<FormState>();
  late final path = TextEditingController(text: widget.routing.corePath);
  late final port = TextEditingController(text: '${widget.routing.port}');
  late final interfaces = NetworkInterface.list(type: InternetAddressType.any);
  late String networkInterface = widget.routing.networkInterface;

  @override
  void dispose() {
    path.dispose();
    port.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      headline('Инструменты', 'Настройте ядро mihomo и способ подключения.'),
      const SizedBox(height: 22),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: surface(
          Form(
            key: form,
            child: Detail(
              icon: Icons.memory_rounded,
              title: 'Настройки mihomo',
              children: [
                const Text('Путь к mihomo.exe', style: fieldLabel),
                const SizedBox(height: 7),
                TextFormField(
                  controller: path,
                  decoration: const InputDecoration(
                    hintText: r'C:\VPN\mihomo.exe',
                  ),
                ),
                const SizedBox(height: 7),
                const Text(
                  'Пустое поле включает поиск рядом с vrout, в рабочей папке и в PATH.',
                  style: caption,
                ),
                const SizedBox(height: 18),
                const Text('Сетевой интерфейс ядра', style: fieldLabel),
                const SizedBox(height: 7),
                FutureBuilder<List<NetworkInterface>>(
                  future: interfaces,
                  builder: (context, snapshot) {
                    final names = {
                      '',
                      if (networkInterface.isNotEmpty) networkInterface,
                      for (final item in snapshot.data ?? <NetworkInterface>[])
                        item.name,
                    };
                    return DropdownButtonFormField<String>(
                      initialValue: networkInterface,
                      isExpanded: true,
                      items: [
                        for (final name in names)
                          DropdownMenuItem(
                            value: name,
                            child: Text(
                              name.isEmpty ? 'По маршрутам Windows' : name,
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => networkInterface = value);
                        }
                      },
                    );
                  },
                ),
                const SizedBox(height: 7),
                const Text(
                  'Выбор адаптера задаёт выход для соединений mihomo, включая замеры задержки.',
                  style: caption,
                ),
                const SizedBox(height: 18),
                const Text('Локальный порт HTTP / SOCKS5', style: fieldLabel),
                const SizedBox(height: 7),
                TextFormField(
                  controller: port,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  validator: (value) {
                    final number = int.tryParse(value ?? '');
                    if (number == null || number < 1 || number > 65535) {
                      return 'Укажите порт от 1 до 65535.';
                    }
                    return widget.routing.inbounds.any(
                          (item) => item.port == number,
                        )
                        ? 'Этот порт уже назначен входу в схеме.'
                        : null;
                  },
                ),
                const SizedBox(height: 14),
                const SizedBox(height: 15),
                FilledButton(
                  onPressed: () {
                    if (form.currentState!.validate()) {
                      widget.onSave(
                        widget.routing.copyWith(
                          corePath: path.text.trim(),
                          networkInterface: networkInterface,
                          port: int.parse(port.text),
                        ),
                      );
                    }
                  },
                  child: const Text('Сохранить настройки'),
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}
