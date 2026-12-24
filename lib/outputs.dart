import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'github_updates.dart';

import 'graph.dart';
import 'local_rules.dart';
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

class RulePicker extends StatefulWidget {
  const RulePicker({
    super.key,
    required this.presets,
    required this.catalog,
    required this.onRules,
    this.onDownload,
    this.local = const [],
    this.loading = false,
  });
  final List<RulePreset> presets;
  final List<ReadyRule> catalog;
  final List<LocalRule> local;
  final VoidCallback onRules;
  final VoidCallback? onDownload;
  final bool loading;

  @override
  State<RulePicker> createState() => _RulePickerState();
}

class _RulePickerState extends State<RulePicker> {
  String query = '';
  bool ready = true;
  bool browseGeodata = false;
  Timer? localSearch;
  Future<void> localSearchQueue = Future.value();
  int searchId = 0;
  Set<String> localMatches = {};
  bool searching = false;
  bool get hasServices => widget.local.any((rule) => rule.isService);
  Iterable<LocalRule> get visibleLocal => !hasServices
      ? widget.local
      : widget.local.where((rule) => rule.isService != browseGeodata);

  @override
  void didUpdateWidget(covariant RulePicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.local != widget.local) findLocal();
  }

  @override
  void dispose() {
    localSearch?.cancel();
    super.dispose();
  }

  void findLocal() {
    localSearch?.cancel();
    final id = ++searchId;
    localMatches = {};
    final rules = visibleLocal.toList();
    searching = ready && query.isNotEmpty && rules.isNotEmpty;
    if (!searching) return;
    final text = query;
    localSearch = Timer(const Duration(milliseconds: 180), () {
      localSearchQueue = localSearchQueue.then((_) async {
        if (!mounted || id != searchId) return;
        var matches = <String>{};
        try {
          matches = await LocalRule.search(rules, text);
        } catch (_) {
          // Name matches remain available when a rule file cannot be searched.
        }
        if (mounted && id == searchId) {
          setState(() {
            localMatches = matches;
            searching = false;
          });
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    bool matches(Iterable<String> fields) =>
        fields.any((field) => field.toLowerCase().contains(query));
    final customResults = ready
        ? const <RulePreset>[]
        : widget.presets
              .where(
                (preset) => matches([
                  preset.name,
                  ...preset.ips,
                  ...preset.domains,
                  ...preset.processes,
                ]),
              )
              .toList();
    final readyResults = !ready || (hasServices && !browseGeodata)
        ? const <ReadyRule>[]
        : widget.catalog
              .where(
                (rule) => matches([
                  rule.name,
                  rule.id,
                  ...rule.entries.map((entry) => entry.split(',')[1]),
                ]),
              )
              .toList();
    final localResults = !ready
        ? const <LocalRule>[]
        : visibleLocal
              .where(
                (rule) =>
                    matches([rule.name, rule.tag, rule.group]) ||
                    localMatches.contains(rule.id),
              )
              .toList();
    return PickerDialog(
      icon: Icons.rule_rounded,
      title: 'Добавить правило',
      searchHint: 'Поиск по правилам',
      onSearch: (text) => setState(() {
        query = text;
        findLocal();
      }),
      tabs: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Готовые')),
              ButtonSegment(value: false, label: Text('Свои')),
            ],
            selected: {ready},
            onSelectionChanged: (value) => setState(() {
              ready = value.single;
              findLocal();
            }),
            showSelectedIcon: false,
          ),
          if (ready && hasServices) ...[
            const SizedBox(height: 6),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Сервисы')),
                ButtonSegment(value: true, label: Text('Геобазы')),
              ],
              selected: {browseGeodata},
              showSelectedIcon: false,
              onSelectionChanged: (value) => setState(() {
                browseGeodata = value.single;
                findLocal();
              }),
            ),
          ],
        ],
      ),
      count: ready
          ? readyResults.length + localResults.length
          : customResults.length,
      noResults: !ready && widget.presets.isEmpty
          ? 'Создайте правило во вкладке «Свои правила».'
          : ready && widget.loading
          ? 'Загрузка списков…'
          : ready && searching
          ? 'Ищем в локальных списках…'
          : ready && widget.catalog.isEmpty && widget.local.isEmpty
          ? 'Скачайте готовые списки с GitHub.'
          : 'Правила не найдены',
      extraAction:
          ready &&
              !widget.loading &&
              widget.catalog.isEmpty &&
              widget.local.isEmpty
          ? FilledButton(
              onPressed: widget.onDownload,
              child: const Text('Скачать списки'),
            )
          : !ready && widget.presets.isEmpty
          ? FilledButton(
              onPressed: widget.onRules,
              child: const Text('Открыть свои правила'),
            )
          : null,
      itemBuilder: (context, index) {
        if (ready) {
          if (index >= readyResults.length) {
            final rule = localResults[index - readyResults.length];
            return GraphNode(
              height: 62,
              icon: rule.group == 'geoip'
                  ? Icons.public_rounded
                  : Icons.language_rounded,
              image: rule.icon,
              title: rule.name,
              subtitle: rule.subtitle,
              color: colors.primary,
              tint: colors.primaryContainer,
              onTap: () => Navigator.pop(context, rule),
            );
          }
          final rule = readyResults[index];
          return GraphNode(
            height: 62,
            icon: Icons.list_alt_rounded,
            image: rule.icon,
            title: rule.name,
            subtitle: 'Условий · ${rule.entries.length}',
            color: colors.primary,
            tint: colors.primaryContainer,
            onTap: () => Navigator.pop(context, rule),
          );
        }
        final preset = customResults[index];
        return GraphNode(
          height: 62,
          icon: Icons.alt_route_rounded,
          title: preset.name,
          subtitle: [
            if (preset.ips.isNotEmpty) 'IP ? ${preset.ips.length}',
            if (preset.domains.isNotEmpty) 'Домены · ${preset.domains.length}',
            if (preset.processes.isNotEmpty)
              'Процессы · ${preset.processes.length}',
          ].join('   '),
          color: colors.primary,
          tint: colors.primaryContainer,
          onTap: () => Navigator.pop(context, preset),
        );
      },
    );
  }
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
  });

  final String title, searchHint, noResults;
  final IconData icon;
  final String? emptyMessage;
  final int count;
  final ValueChanged<String> onSearch;
  final IndexedWidgetBuilder itemBuilder;
  final Widget? extraAction;
  final Widget? tabs;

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
          : CustomScrollView(
              primary: false,
              slivers: [
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search_rounded),
                          hintText: searchHint,
                        ),
                        onChanged: (text) =>
                            onSearch(text.trim().toLowerCase()),
                      ),
                      const SizedBox(height: 12),
                      if (tabs != null) ...[tabs!, const SizedBox(height: 12)],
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
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Закрыть'),
      ),
      ?extraAction,
    ],
  );
}
