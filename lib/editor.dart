import 'package:material_ui/material_ui.dart';

import 'glass_select.dart';
import 'routing.dart';
import 'theme.dart';
import 'vrout_dialog.dart';

class RuleEditor extends StatefulWidget {
  const RuleEditor({
    super.key,
    required this.routing,
    required this.initial,
    required this.onSave,
    this.onRemove,
    this.onMove,
    this.onOpenPresets,
  });

  final Routing routing;
  final RouteRule initial;
  final ValueChanged<RouteRule> onSave;
  final VoidCallback? onRemove;
  final ValueChanged<int>? onMove;
  final VoidCallback? onOpenPresets;

  @override
  State<RuleEditor> createState() => _RuleEditorState();
}

class _RuleEditorState extends State<RuleEditor> {
  final form = GlobalKey<FormState>();
  late final title = TextEditingController(text: widget.initial.title);
  late final value = TextEditingController(text: widget.initial.value);
  late RuleKind kind = widget.initial.kind;
  late String selected = switch (kind) {
    RuleKind.preset => 'preset:${widget.initial.value}',
    _ => 'legacy:${kind.name}',
  };
  late bool enabled = widget.initial.enabled;
  bool get legacy => kind != RuleKind.preset;

  void save() {
    if (!form.currentState!.validate()) return;
    final presetId = kind == RuleKind.preset ? selected.substring(7) : '';
    final name = legacy
        ? title.text.trim()
        : widget.routing.rulePreset(presetId)!.name;
    widget.onSave(
      RouteRule(
        widget.initial.id,
        name,
        kind,
        legacy ? value.text.trim() : presetId,
        widget.initial.target,
        enabled: enabled,
        icon:
            kind == RuleKind.process &&
                value.text.trim().toLowerCase() ==
                    widget.initial.value.toLowerCase()
            ? widget.initial.icon
            : null,
      ),
    );
  }

  @override
  void dispose() {
    title.dispose();
    value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final index = widget.routing.rules.indexWhere(
      (rule) => rule.id == widget.initial.id,
    );
    final editing = index >= 0;
    final available = widget.routing.available(widget.initial.target);
    final legacyTypes = RuleKind.values.where(
      (type) =>
          type != RuleKind.preset &&
          type != RuleKind.ready &&
          type != RuleKind.geo &&
          type != RuleKind.dns &&
          type != RuleKind.wildcard,
    );
    final allowLegacy = widget.initial.kind != RuleKind.preset;
    return VroutDialog(
      title: Text(editing ? 'Редактировать правило' : 'Новое правило'),
      icon: Icons.alt_route_rounded,
      content: Form(
        key: form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (editing) ...[
              Row(
                children: [
                  const IconTile.accent(Icons.tune_rounded),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Параметры правила',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Выше по приоритету',
                    icon: const Icon(Icons.keyboard_arrow_up, size: 19),
                    visualDensity: VisualDensity.compact,
                    onPressed: index > 0 ? () => widget.onMove?.call(-1) : null,
                  ),
                  IconButton(
                    tooltip: 'Ниже по приоритету',
                    icon: const Icon(Icons.keyboard_arrow_down, size: 19),
                    visualDensity: VisualDensity.compact,
                    onPressed: index < widget.routing.rules.length - 1
                        ? () => widget.onMove?.call(1)
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 15),
            ],
            const Text('Правило для блока', style: fieldLabel),
            const SizedBox(height: 6),
            GlassSelect<String>(
              initialValue: selected,
              items: [
                if (kind == RuleKind.preset &&
                    widget.routing.rulePreset(selected.substring(7)) == null)
                  DropdownMenuItem(
                    value: selected,
                    enabled: false,
                    child: const Text('Выберите правило'),
                  ),
                for (final preset in widget.routing.rulePresets)
                  DropdownMenuItem(
                    value: 'preset:${preset.id}',
                    child: Text(
                      preset.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (allowLegacy)
                  for (final type in legacyTypes)
                    DropdownMenuItem(
                      value: 'legacy:${type.name}',
                      child: Text(
                        type.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
              ],
              validator: (_) =>
                  kind == RuleKind.preset &&
                      widget.routing.rulePreset(selected.substring(7)) == null
                  ? 'Выберите сохранённое правило.'
                  : null,
              onChanged: (item) => setState(() {
                selected = item!;
                kind = selected.startsWith('preset:')
                    ? RuleKind.preset
                    : RuleKind.values.byName(selected.substring(7));
              }),
            ),
            if (legacy) ...[
              const SizedBox(height: 11),
              const Text('Название', style: fieldLabel),
              const SizedBox(height: 6),
              TextFormField(
                controller: title,
                decoration: const InputDecoration(hintText: 'Например, GitHub'),
                validator: (text) =>
                    (text ?? '').trim().isEmpty ? 'Введите название.' : null,
              ),
              const SizedBox(height: 11),
              const Text('Значение', style: fieldLabel),
              const SizedBox(height: 6),
              TextFormField(
                controller: value,
                decoration: InputDecoration(hintText: kind.hint),
                validator: (text) => kind.validate(text ?? ''),
              ),
            ] else if (widget.routing.rulePresets.isEmpty)
              TextButton(
                onPressed: widget.onOpenPresets,
                child: const Text('Создать правило во вкладке «Свои правила»'),
              ),
            const SizedBox(height: 11),
            if (editing && available) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  const Expanded(
                    child: Text('Правило включено', style: fieldLabel),
                  ),
                  Switch(
                    value: enabled,
                    onChanged: (value) => setState(() => enabled = value),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (widget.onRemove != null)
          TextButton.icon(
            onPressed: widget.onRemove,
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            icon: const Icon(Icons.delete_outline_rounded, size: 17),
            label: const Text('Удалить правило'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: save,
          child: Text(editing ? 'Сохранить правило' : 'Добавить правило'),
        ),
      ],
    );
  }
}

class RulePresetEditor extends StatefulWidget {
  const RulePresetEditor({super.key, required this.initial});
  final RulePreset initial;

  @override
  State<RulePresetEditor> createState() => _RulePresetEditorState();
}

class _RulePresetEditorState extends State<RulePresetEditor> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.initial.name);
  late final ips = TextEditingController(text: widget.initial.ips.join('\n'));
  late final domains = TextEditingController(
    text: widget.initial.domains.join('\n'),
  );
  late final processes = TextEditingController(
    text: widget.initial.processes.join('\n'),
  );
  bool missing = false;

  void save() {
    if (!form.currentState!.validate()) return;
    final preset = RulePreset(
      widget.initial.id,
      name.text.trim(),
      RulePreset.entries(ips.text),
      RulePreset.entries(domains.text),
      RulePreset.entries(processes.text),
    );
    if (preset.ips.isEmpty &&
        preset.domains.isEmpty &&
        preset.processes.isEmpty) {
      setState(() => missing = true);
      return;
    }
    Navigator.pop(context, preset);
  }

  @override
  void dispose() {
    for (final controller in [name, ips, domains, processes]) {
      controller.dispose();
    }
    super.dispose();
  }

  Widget field(
    String label,
    String help,
    TextEditingController controller, {
    RuleCondition? Function(String)? parse,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 11, 14, 9),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: fieldLabel),
        TextFormField(
          controller: controller,
          autofocus: parse == null,
          minLines: parse == null ? 1 : 2,
          maxLines: parse == null ? 1 : 4,
          decoration: InputDecoration(
            filled: false,
            contentPadding: const EdgeInsets.symmetric(vertical: 7),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: UnderlineInputBorder(
              borderSide: BorderSide(
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            errorBorder: InputBorder.none,
            focusedErrorBorder: InputBorder.none,
            hintText: help,
            errorMaxLines: 2,
          ),
          validator: (text) {
            if (parse == null) {
              return (text ?? '').trim().isEmpty ? 'Введите название.' : null;
            }
            for (final value in RulePreset.entries(text ?? '')) {
              if (parse(value) == null) return 'Проверьте «$value».';
            }
            return null;
          },
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => VroutDialog(
    title: Text(
      widget.initial.name.isEmpty ? 'Новое правило' : 'Изменить правило',
    ),
    icon: Icons.rule_rounded,
    description: 'Вводите условия с новой строки или через запятую. Срабатывает любое совпадение.',
    content: Form(
      key: form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Builder(
            builder: (context) => DecoratedBox(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  field('Название', 'Discord', name),
                  const Divider(height: 1, indent: 14, endIndent: 14),
                  field(
                    'IP-адрес или сеть',
                    '192.0.2.1, 2001:db8::/32',
                    ips,
                    parse: RulePreset.ipCondition,
                  ),
                  const Divider(height: 1, indent: 14, endIndent: 14),
                  field(
                    'Домен',
                    'discord.com, *.discord.com',
                    domains,
                    parse: RulePreset.domainCondition,
                  ),
                  const Divider(height: 1, indent: 14, endIndent: 14),
                  field(
                    'Имя процесса',
                    'Discord.exe',
                    processes,
                    parse: RulePreset.processCondition,
                  ),
                ],
              ),
            ),
          ),
          if (missing)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Добавьте хотя бы одно условие.',
                style: TextStyle(color: Palette.red),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Отмена'),
      ),
      FilledButton(onPressed: save, child: const Text('Сохранить')),
    ],
  );
}

class DnsEditor extends StatefulWidget {
  const DnsEditor({super.key, required this.initial, this.onAdvanced});
  final DnsSettings initial;
  final VoidCallback? onAdvanced;

  @override
  State<DnsEditor> createState() => _DnsEditorState();
}

class _DnsEditorState extends State<DnsEditor> {
  final form = GlobalKey<FormState>();
  late final primary = TextEditingController(
    text: widget.initial.primary.join('\n'),
  );
  late final fallback = TextEditingController(
    text: widget.initial.fallback.join('\n'),
  );

  @override
  void dispose() {
    primary.dispose();
    fallback.dispose();
    super.dispose();
  }

  Widget servers(
    String title,
    String hint,
    TextEditingController controller, {
    bool required = false,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(title, style: fieldLabel),
      const SizedBox(height: 7),
      TextFormField(
        controller: controller,
        minLines: required ? 4 : 2,
        maxLines: 6,
        autocorrect: false,
        enableSuggestions: false,
        style: mono,
        decoration: InputDecoration(hintText: hint, errorMaxLines: 2),
        validator: (text) {
          final values = RulePreset.entries(text ?? '');
          if (required && values.isEmpty) return 'Укажите основной DNS-сервер.';
          for (final value in values) {
            if (DnsSettings.endpoint(value) == null) {
              return 'Проверьте «$value».';
            }
          }
          return null;
        },
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => VroutDialog(
    title: const Text('DNS-запросы'),
    icon: Icons.dns_outlined,
    description:
        'Основные и резервные серверы используют выход, выбранный на схеме.',
    content: Form(
      key: form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          servers(
            'Основные серверы',
            'https://1.1.1.1/dns-query',
            primary,
            required: true,
          ),
          const SizedBox(height: 16),
          servers('Резервные серверы', '9.9.9.9', fallback),
          const SizedBox(height: 8),
          const Text(
            'По одному адресу на строку. Поддерживаются IP, https://, tls://, tcp:// и udp://.',
            style: caption,
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () {
                primary.text = DnsSettings.defaultPrimary.join('\n');
                fallback.text = DnsSettings.defaultFallback.join('\n');
              },
              child: const Text('Восстановить стандартные серверы'),
            ),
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
          if (!form.currentState!.validate()) return;
          Navigator.pop(
            context,
            widget.initial.copyWith(
              primary: RulePreset.entries(primary.text),
              fallback: RulePreset.entries(fallback.text),
            ),
          );
        },
        child: const Text('Сохранить'),
      ),
      if (widget.onAdvanced case final open?)
        TextButton(onPressed: open, child: const Text('Все настройки DNS')),
    ],
  );
}

class Detail extends StatelessWidget {
  const Detail({
    super.key,
    required this.icon,
    required this.title,
    required this.children,
  });
  final IconData icon;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          IconTile.accent(icon),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      const SizedBox(height: 20),
      ...children,
    ],
  );
}
