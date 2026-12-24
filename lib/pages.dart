import 'package:material_ui/material_ui.dart';

import 'app_preferences.dart';
import 'byte_format.dart';
import 'editor.dart';
import 'glass_surface.dart';
import 'routing.dart';
import 'theme.dart';
import 'vrout_dialog.dart';

enum Section {
  panel('Панель', Icons.grid_view_rounded),
  rules('Свои правила', Icons.rule_rounded),
  stats('Статистика', Icons.query_stats_rounded),
  profiles('Профили', Icons.description_outlined),
  tools('Инструменты', Icons.work_outline_rounded);

  const Section(this.label, this.icon);
  final String label;
  final IconData icon;

  String localized(BuildContext context) =>
      uiText(context, label, switch (this) {
        Section.panel => 'Dashboard',
        Section.rules => 'Custom rules',
        Section.stats => 'Statistics',
        Section.profiles => 'Profiles',
        Section.tools => 'Tools',
      });
}

Widget surface(Widget child, {EdgeInsets padding = const EdgeInsets.all(19)}) =>
    Builder(
      builder: (context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: child,
      ),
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
  });
  final bool compact;
  final Section section;
  final ValueChanged<Section> onNavigate;
  final VoidCallback? onCollapse;
  final Widget connection;

  @override
  Widget build(BuildContext context) => Container(
    width: compact ? 62 : 213,
    decoration: BoxDecoration(
      border: BorderDirectional(
        end: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
    ),
    child: GlassSurface(
      sidebar: true,
      radius: 0,
      color: Theme.of(context).colorScheme.surfaceContainerLow,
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
                            message: item.localized(context),
                            child: Material(
                              color: section == item
                                  ? Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerHighest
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
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .primary,
                                              borderRadius:
                                                  BorderRadius.circular(3),
                                            ),
                                          ),
                                        ),
                                      Row(
                                        mainAxisAlignment: compact
                                            ? MainAxisAlignment.center
                                            : MainAxisAlignment.start,
                                        children: [
                                          if (!compact)
                                            const SizedBox(width: 12),
                                          Icon(
                                            item.icon,
                                            color: section == item
                                                ? Theme.of(context)
                                                      .colorScheme
                                                      .primary
                                                : Theme.of(context)
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                            size: 21,
                                          ),
                                          if (!compact) ...[
                                            const SizedBox(width: 11),
                                            Flexible(
                                              child: Text(
                                                item.localized(context),
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  color: section == item
                                                      ? Theme.of(context)
                                                            .colorScheme
                                                            .onSurface
                                                      : Theme.of(context)
                                                            .colorScheme
                                                            .onSurfaceVariant,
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
                    hoverColor: Theme.of(context).colorScheme.primary
                        .withValues(alpha: .16),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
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
        uiText(context, 'Свои правила', 'Custom rules'),
        uiText(
          context,
          'Сохраните IP-адреса, домены и процессы и выберите правило на схеме.',
          'Save IP addresses, domains, and processes, then select the rule on the graph.',
        ),
        FilledButton.icon(
          onPressed: onAdd,
          icon: const Icon(Icons.add_rounded),
          label: Text(uiText(context, 'Создать правило', 'Create rule')),
        ),
      ),
      const SizedBox(height: 22),
      if (presets.isEmpty)
        surface(const Text('Сохранённых правил пока нет.', style: caption)),
      for (final preset in presets)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: surface(
            Material(
              type: MaterialType.transparency,
              child: ListTile(
                leading: const IconTile.accent(Icons.rule_rounded),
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
        uiText(context, 'Профили', 'Profiles'),
        uiText(
          context,
          'Добавьте ссылку на VPN-подписку.',
          'Add a VPN subscription link.',
        ),
        FilledButton.icon(
          onPressed: importing ? null : onAdd,
          icon: const Icon(Icons.add_rounded),
          label: Text(
            importing
                ? uiText(context, 'Загрузка…', 'Loading…')
                : uiText(context, 'Добавить подписку', 'Add subscription'),
          ),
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
    final colors = Theme.of(context).colorScheme;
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
              const IconTile.accent(Icons.description_outlined, size: 40),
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
              color: colors.surfaceContainerHigh,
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
                    backgroundColor: colors.primaryContainer,
                    color: progress == 1 ? Palette.yellow : colors.primary,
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
  Widget build(BuildContext context) => VroutDialog(
    icon: Icons.description_outlined,
    title: Text(
      widget.profile == null ? 'Новая подписка' : 'Настройки подписки',
    ),
    content: Form(
      key: form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: url,
            autofocus: true,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Ссылка подписки',
              prefixIcon: Icon(Icons.link_rounded),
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
            controller: name,
            decoration: InputDecoration(
              labelText: 'Своё название (необязательно)',
              hintText:
                  widget.profile?.metadata.title ?? 'Название от провайдера',
            ),
          ),
          const SizedBox(height: 24),
          Text(
            uiText(context, 'Параметры запроса', 'Request settings'),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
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
          const SizedBox(height: 12),
          const Divider(height: 1),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Передавать HWID'),
            subtitle: const Text(
              'Сервер подписки получит идентификатор, имя устройства и сведения об ОС.',
            ),
            value: sendHwid,
            onChanged: (value) => setState(() => sendHwid = value),
          ),
        ],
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
