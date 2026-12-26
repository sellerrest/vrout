import 'package:material_ui/material_ui.dart';

import 'geobases.dart';
import 'glass_select.dart';

import 'graph.dart';
import 'windows_apps.dart';
import 'routing.dart';
import 'theme.dart';
import 'vrout_dialog.dart';

class OutputPicker extends StatefulWidget {
  const OutputPicker({
    super.key,
    required this.routing,
    required this.delays,
    required this.pinging,
    required this.onPing,
    required this.onProfiles,
  });

  final Routing routing;
  final Map<String, int?> delays;
  final Set<String> pinging;
  final Future<void> Function(RouteTarget target) onPing;
  final VoidCallback onProfiles;

  @override
  State<OutputPicker> createState() => _OutputPickerState();
}

class _OutputPickerState extends State<OutputPicker> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final routing = widget.routing;
    final placed = routing.graphTargets.map((target) => target.key).toSet();
    final all = [
      for (final profile in routing.profiles)
        for (final node in profile.nodes)
          (
            profile: profile,
            node: node,
            target: RouteTarget('VPN', profile.id, node.name),
          ),
    ].where((entry) => !placed.contains(entry.target.key)).toList();
    final visible = all
        .where(
          (entry) => '${entry.node.name} ${entry.profile.displayName}'
              .toLowerCase()
              .contains(query),
        )
        .toList();

    return PickerDialog(
      icon: Icons.dns_outlined,
      title: 'Добавить выход',
      searchHint: 'Сервер или подписка',
      onSearch: (value) => setState(() => query = value),
      emptyMessage: all.isEmpty
          ? routing.profiles.isEmpty
                ? 'Добавьте подписку, чтобы выбрать VPN-сервер.'
                : 'Все серверы из подписок уже на схеме.'
          : null,
      noResults: 'Серверы не найдены',
      count: visible.length,
      extraAction: routing.profiles.isEmpty
          ? FilledButton(
              onPressed: widget.onProfiles,
              child: const Text('Открыть профили'),
            )
          : null,
      itemBuilder: (context, index) {
        final entry = visible[index];
        final target = entry.target;
        final label = serverLabel(entry.node.name);
        final active = widget.pinging.contains(target.key);
        final checked = widget.delays.containsKey(target.key);
        final delay = widget.delays[target.key];
        return GraphNode(
          height: 62,
          icon: Icons.dns_outlined,
          title: label.title,
          flag: label.flag,
          subtitle: active
              ? 'Проверяется…'
              : checked
              ? '${entry.profile.displayName} · ${delay == null ? 'Нет ответа' : '$delay мс'}'
              : '${entry.profile.displayName} · ${entry.node.type}',
          color: colors.primary,
          tint: colors.primaryContainer,
          onTap: () => Navigator.pop(context, target),
          action: IconButton(
            tooltip: 'Измерить задержку ${label.title}',
            icon: const Icon(Icons.speed_rounded, size: 18),
            onPressed: active
                ? null
                : () async {
                    final measurement = widget.onPing(target);
                    setState(() {});
                    await measurement;
                    if (mounted) setState(() {});
                  },
          ),
        );
      },
    );
  }
}

enum _RuleTab { apps, geo, custom }

typedef _RulePickerRow = ({
  Object choice,
  String title,
  String subtitle,
  IconData icon,
  List<String> search,
});

class RulePicker extends StatefulWidget {
  const RulePicker({
    super.key,
    required this.presets,
    required this.geobases,
    required this.onRules,
    required this.onGeobases,
    this.scanApps = scanWindowsApps,
  });

  final List<RulePreset> presets;
  final GeoRepository geobases;
  final VoidCallback onRules, onGeobases;
  final Future<List<WindowsApp>> Function() scanApps;

  @override
  State<RulePicker> createState() => _RulePickerState();
}

class _RulePickerState extends State<RulePicker> {
  final search = TextEditingController();
  _RuleTab tab = _RuleTab.apps;
  String query = '';
  late Future<List<WindowsApp>> apps = widget.scanApps();
  Future<List<GeoSource>>? sources;
  Future<List<GeoCategory>>? categories;
  GeoSource? selected;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<List<GeoSource>> loadSources() async {
    final list = await widget.geobases.sources();
    if (mounted && list.isNotEmpty) selectSource(list.first);
    return list;
  }

  void selectSource(GeoSource source) => setState(() {
    selected = source;
    categories = widget.geobases.categories(source);
    categories!.ignore();
  });

  Future<void> addProcess() async {
    final app = await showVroutDialog<WindowsApp>(
      context: context,
      builder: (_) => _ProcessRuleDialog(
        initial: WindowsApp.validProcess(query) ? query : '',
      ),
    );
    if (mounted && app != null) Navigator.pop(context, app);
  }

  @override
  Widget build(BuildContext context) => switch (tab) {
    _RuleTab.apps => FutureBuilder(
      future: apps,
      builder: (context, snapshot) => dialog(
        [
          for (final app in snapshot.data ?? const <WindowsApp>[])
            (
              choice: app,
              title: app.name,
              subtitle: app.process,
              icon: Icons.desktop_windows_outlined,
              search: [app.name, app.process],
            ),
        ],
        empty: snapshot.hasError
            ? 'Не удалось прочитать список приложений Windows.'
            : snapshot.connectionState != ConnectionState.done
            ? 'Ищем установленные приложения…'
            : snapshot.data?.isEmpty == true
            ? 'Windows не вернула список приложений. Имя процесса можно указать в своих правилах.'
            : 'Приложения не найдены',
        extra: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton(
              onPressed: addProcess,
              child: const Text('По имени процесса'),
            ),
            IconButton(
              tooltip: 'Пересканировать приложения',
              onPressed: snapshot.connectionState != ConnectionState.done
                  ? null
                  : () => setState(() => apps = widget.scanApps()),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
      ),
    ),
    _RuleTab.geo => FutureBuilder(
      future: sources,
      builder: (context, available) => FutureBuilder(
        future: categories,
        builder: (context, snapshot) {
          final source = selected;
          final rows = <_RulePickerRow>[
            if (source != null &&
                snapshot.connectionState == ConnectionState.done)
              for (final category in snapshot.data ?? const <GeoCategory>[])
                (
                  choice: (source: source, category: category),
                  title: category.tag.toUpperCase(),
                  subtitle: '${source.kind.title} · ${category.count} условий',
                  icon: Icons.public_rounded,
                  search: [category.tag],
                ),
          ];
          final error = snapshot.error ?? available.error;
          return dialog(
            rows,
            empty: error != null
                ? (error is FormatException
                      ? error.message
                      : 'Не удалось загрузить геобазу. Проверьте подключение.')
                : snapshot.connectionState != ConnectionState.done
                ? 'Загружаем категории геобазы…'
                : 'Категории не найдены',
            footer: source == null || available.data == null
                ? null
                : GlassSelect<String>(
                    key: ValueKey(source.id),
                    initialValue: source.id,
                    decoration: const InputDecoration(labelText: 'Геобаза'),
                    items: [
                      for (final item in available.data!)
                        DropdownMenuItem(
                          value: item.id,
                          child: Text(item.name),
                        ),
                    ],
                    onChanged: (id) {
                      if (id != null && id != source.id) {
                        selectSource(
                          available.data!.firstWhere((item) => item.id == id),
                        );
                      }
                    },
                  ),
            extra: TextButton(
              onPressed: widget.onGeobases,
              child: const Text('Настроить геобазы'),
            ),
          );
        },
      ),
    ),
    _RuleTab.custom => dialog(
      [
        for (final preset in widget.presets)
          (
            choice: preset,
            title: preset.name,
            subtitle: [
              if (preset.ips.isNotEmpty) 'IP · ${preset.ips.length}',
              if (preset.domains.isNotEmpty)
                'Домены · ${preset.domains.length}',
              if (preset.processes.isNotEmpty)
                'Процессы · ${preset.processes.length}',
            ].join('   '),
            icon: Icons.alt_route_rounded,
            search: [
              preset.name,
              ...preset.ips,
              ...preset.domains,
              ...preset.processes,
            ],
          ),
      ],
      empty: widget.presets.isEmpty
          ? 'Создайте правило во вкладке «Свои правила».'
          : 'Правила не найдены',
      extra: widget.presets.isEmpty
          ? TextButton(
              onPressed: widget.onRules,
              child: const Text('Открыть свои правила'),
            )
          : null,
    ),
  };

  Widget dialog(
    List<_RulePickerRow> rows, {
    required String empty,
    Widget? footer,
    Widget? extra,
  }) {
    final results = rows
        .where(
          (row) =>
              row.search.any((field) => field.toLowerCase().contains(query)),
        )
        .toList();
    return PickerDialog(
      icon: Icons.rule_rounded,
      title: 'Добавить правило',
      searchHint: switch (tab) {
        _RuleTab.apps => 'Поиск по приложению или процессу',
        _RuleTab.geo => 'Поиск по категориям геобазы',
        _RuleTab.custom => 'Поиск по своим правилам',
      },
      onSearch: (text) => setState(() => query = text),
      searchController: search,
      tabs: SegmentedButton<_RuleTab>(
        segments: const [
          ButtonSegment(value: _RuleTab.apps, label: Text('Приложения')),
          ButtonSegment(value: _RuleTab.geo, label: Text('Геобазы')),
          ButtonSegment(value: _RuleTab.custom, label: Text('Свои')),
        ],
        selected: {tab},
        showSelectedIcon: false,
        onSelectionChanged: (value) => setState(() {
          tab = value.single;
          if (tab == _RuleTab.geo) sources ??= loadSources();
        }),
      ),
      footer: footer,
      extraAction: extra,
      count: results.length,
      noResults: empty,
      itemBuilder: (context, index) {
        final row = results[index];
        final choice = row.choice;
        final colors = Theme.of(context).colorScheme;
        return GraphNode(
          height: 62,
          icon: row.icon,
          image: choice is WindowsApp ? choice.icon : null,
          title: row.title,
          subtitle: row.subtitle,
          color: colors.primary,
          tint: colors.primaryContainer,
          onTap: () => Navigator.pop(context, choice),
        );
      },
    );
  }
}

class _ProcessRuleDialog extends StatefulWidget {
  const _ProcessRuleDialog({required this.initial});
  final String initial;

  @override
  State<_ProcessRuleDialog> createState() => _ProcessRuleDialogState();
}

class _ProcessRuleDialogState extends State<_ProcessRuleDialog> {
  final form = GlobalKey<FormState>();
  late final executable = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    executable.dispose();
    super.dispose();
  }

  void submit() {
    if (!form.currentState!.validate()) return;
    final name = executable.text.trim();
    Navigator.pop(
      context,
      WindowsApp(name.substring(0, name.length - 4), name),
    );
  }

  @override
  Widget build(BuildContext context) => VroutDialog(
    icon: Icons.desktop_windows_outlined,
    title: const Text('Правило по имени процесса'),
    content: Form(
      key: form,
      child: TextFormField(
        autofocus: true,
        controller: executable,
        decoration: const InputDecoration(
          labelText: 'Имя .exe',
          hintText: 'AnyDesk.exe',
        ),
        validator: (value) => WindowsApp.validProcess(value ?? '')
            ? null
            : 'Укажите имя файла с расширением .exe.',
        onFieldSubmitted: (_) => submit(),
      ),
    ),
    actions: [FilledButton(onPressed: submit, child: const Text('Добавить'))],
  );
}

class PickerDialog extends StatelessWidget {
  const PickerDialog({
    super.key,
    required this.icon,
    required this.title,
    required this.searchHint,
    required this.onSearch,
    required this.noResults,
    required this.count,
    required this.itemBuilder,
    this.emptyMessage,
    this.extraAction,
    this.tabs,
    this.footer,
    this.searchController,
  });

  final String title, searchHint, noResults;
  final IconData icon;
  final String? emptyMessage;
  final int count;
  final ValueChanged<String> onSearch;
  final IndexedWidgetBuilder itemBuilder;
  final Widget? extraAction;
  final Widget? tabs;
  final Widget? footer;
  final TextEditingController? searchController;

  @override
  Widget build(BuildContext context) => VroutDialog(
    icon: icon,
    width: 560,
    title: Text(title),
    scrollBody: false,
    content: SizedBox(
      width: 470,
      height: emptyMessage == null
          ? (MediaQuery.sizeOf(context).height * .48).clamp(80.0, 390.0)
          : null,
      child: emptyMessage != null
          ? Text(emptyMessage!, style: caption)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: CustomScrollView(
                    primary: false,
                    slivers: [
                      SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              controller: searchController,
                              decoration: InputDecoration(
                                prefixIcon: const Icon(Icons.search_rounded),
                                hintText: searchHint,
                              ),
                              onChanged: (text) =>
                                  onSearch(text.trim().toLowerCase()),
                            ),
                            const SizedBox(height: 12),
                            if (tabs != null) ...[
                              tabs!,
                              const SizedBox(height: 12),
                            ],
                          ],
                        ),
                      ),
                      if (count == 0)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Text(noResults, style: caption),
                          ),
                        )
                      else
                        SliverList.separated(
                          itemCount: count,
                          separatorBuilder: (_, _) => const SizedBox(height: 6),
                          itemBuilder: itemBuilder,
                        ),
                    ],
                  ),
                ),
                if (footer != null) ...[const SizedBox(height: 8), footer!],
              ],
            ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Закрыть'),
      ),
      ?extraAction,
    ],
  );
}
