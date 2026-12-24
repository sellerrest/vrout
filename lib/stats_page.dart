import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'app_preferences.dart';
import 'byte_format.dart';
import 'pages.dart';
import 'telemetry.dart';
import 'theme.dart';

const _figure = TextStyle(
  fontSize: 35,
  height: 1.08,
  fontWeight: FontWeight.w800,
  letterSpacing: -1,
  fontFeatures: [FontFeature.tabularFigures()],
);

enum RequestTab {
  active('Активные соединения'),
  recent('Последние запросы'),
  dns('DNS-запросы');

  const RequestTab(this.label);
  final String label;
}

class StatsPage extends StatefulWidget {
  const StatsPage({super.key, required this.stats});
  final MihomoStats stats;

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  RequestTab tab = RequestTab.active;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.stats,
    builder: (context, _) {
      final stats = widget.stats;
      final colors = Theme.of(context).colorScheme;
      final upload = Color.lerp(colors.primary, colors.onSurface, .34)!;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          headline(
            uiText(context, 'Статистика', 'Statistics'),
            uiText(
              context,
              'Трафик, память и соединения mihomo.',
              'mihomo traffic, memory, and connections.',
            ),
          ),
          const SizedBox(height: 22),
          LayoutBuilder(
            builder: (context, box) {
              const gap = 14.0;
              final columns = box.maxWidth >= 795
                  ? 3
                  : box.maxWidth >= 510
                  ? 2
                  : 1;
              final width = (box.maxWidth - (columns - 1) * gap) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  SizedBox(
                    width: width,
                    child: TrafficCard(
                      title: 'Отдача',
                      icon: Icons.arrow_upward_rounded,
                      color: upload,
                      history: stats.up,
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: TrafficCard(
                      title: 'Загрузка',
                      icon: Icons.arrow_downward_rounded,
                      color: colors.primary,
                      history: stats.down,
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: MemoryCard(app: stats.appMemory, core: stats.memory),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 18),
          RequestTable(
            tab: tab,
            stats: stats,
            onTab: (next) => setState(() => tab = next),
          ),
        ],
      );
    },
  );
}

class TrafficCard extends StatelessWidget {
  const TrafficCard({
    super.key,
    required this.title,
    required this.icon,
    required this.color,
    required this.history,
  });
  final String title;
  final IconData icon;
  final Color color;
  final RateHistory history;

  @override
  Widget build(BuildContext context) {
    final amount = byteQuantity(history.rate);
    return MetricCard(
      chart: TrafficPlot(history.samples.toList(growable: false), color),
      children: [
        Row(
          children: [
            Icon(icon, size: 17, color: color),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: fieldLabel)),
            Flexible(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  'Пик ${formatBytes(history.peak)}/с',
                  textAlign: TextAlign.end,
                  style: caption,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 13),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 5,
          children: [
            Text(amount.number, style: _figure),
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                '${amount.unit}/с',
                style: fieldLabel.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text('Всего ${formatBytes(history.total)}', style: caption),
        const SizedBox(height: 42),
      ],
    );
  }
}

class MemoryCard extends StatelessWidget {
  const MemoryCard({super.key, required this.app, required this.core});
  final int app;
  final int? core;

  @override
  Widget build(BuildContext context) {
    final total = app + (core ?? 0);
    final colors = Theme.of(context).colorScheme;
    final coreColor = Color.lerp(colors.surfaceContainer, colors.primary, .52)!;
    final amount = byteQuantity(total);
    final percent = total == 0 ? 0.0 : app / total;
    return MetricCard(
      children: [
        Row(
          children: [
            Icon(
              Icons.memory_outlined,
              size: 17,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            SizedBox(width: 8),
            Expanded(child: Text('Память', style: fieldLabel)),
          ],
        ),
        const SizedBox(height: 13),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 5,
          children: [
            Text(amount.number, style: _figure),
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                amount.unit,
                style: fieldLabel.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 7,
            child: LayoutBuilder(
              builder: (context, box) => Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: box.maxWidth * percent,
                    child: ColoredBox(color: colors.primary),
                  ),
                  Expanded(child: ColoredBox(color: coreColor)),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 16,
          runSpacing: 5,
          children: [
            MemoryLabel(label: 'Приложение', color: colors.primary, bytes: app),
            MemoryLabel(label: 'Ядро', color: coreColor, bytes: core),
          ],
        ),
      ],
    );
  }
}

class MemoryLabel extends StatelessWidget {
  const MemoryLabel({
    super.key,
    required this.label,
    required this.color,
    required this.bytes,
  });
  final String label;
  final Color color;
  final int? bytes;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      StatusDot(color),
      Text(label, style: caption),
      Text(formatBytes(bytes), style: fieldLabel),
    ],
  );
}

class MetricCard extends StatelessWidget {
  const MetricCard({super.key, required this.children, this.chart});
  final List<Widget> children;
  final CustomPainter? chart;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(20),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Stack(
        children: [
          if (chart != null)
            Positioned(
              left: 1,
              right: 1,
              bottom: 1,
              height: 64,
              child: CustomPaint(painter: chart),
            ),
          Container(
            constraints: const BoxConstraints(minHeight: 176),
            padding: const EdgeInsetsDirectional.fromSTEB(18, 16, 18, 15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: children,
            ),
          ),
        ],
      ),
    ),
  );
}

class TrafficPlot extends CustomPainter {
  const TrafficPlot(this.samples, this.color);
  final List<int> samples;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final max = samples.fold(1, math.max);
    final values = [0, ...samples];
    final step = size.width / 60;
    final origin = size.width - (values.length - 1) * step;
    final points = [
      for (final (index, amount) in values.indexed)
        Offset(
          origin + index * step,
          size.height - 3 - amount / max * (size.height - 8),
        ),
    ];
    final line = Path()..moveTo(0, size.height - 3);
    var previous = points.first;
    line.lineTo(previous.dx, previous.dy);
    for (final point in points.skip(1)) {
      final mid = (previous.dx + point.dx) / 2;
      line.cubicTo(mid, previous.dy, mid, point.dy, point.dx, point.dy);
      previous = point;
    }
    final fill = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: .28), color.withValues(alpha: .05)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7,
    );
  }

  @override
  bool shouldRepaint(covariant TrafficPlot oldDelegate) =>
      oldDelegate.samples != samples || oldDelegate.color != color;
}

class RequestTable extends StatefulWidget {
  const RequestTable({
    super.key,
    required this.tab,
    required this.stats,
    required this.onTab,
  });
  final RequestTab tab;
  final MihomoStats stats;
  final ValueChanged<RequestTab> onTab;

  @override
  State<RequestTable> createState() => _RequestTableState();
}

class _RequestTableState extends State<RequestTable> {
  final horizontal = ScrollController();

  @override
  void dispose() {
    horizontal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final RequestTable(:tab, :stats, :onTab) = widget;
    final counts = [stats.active.length, stats.recentCount, stats.dnsCount];
    final entries = switch (tab) {
      RequestTab.active => stats.active,
      RequestTab.recent => stats.recent.map(stats.withTransfer).toList(),
      RequestTab.dns => stats.dns.toList(),
    };
    return surface(
      padding: const EdgeInsets.all(14),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final item in RequestTab.values)
                ChoiceChip(
                  label: Text('${counts[item.index]}  ${item.label}'),
                  selected: tab == item,
                  showCheckmark: false,
                  onSelected: (_) => onTab(item),
                  selectedColor: Theme.of(context).colorScheme.primary,
                  backgroundColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHigh,
                  side: BorderSide.none,
                  shape: const StadiumBorder(),
                  labelStyle: fieldLabel.copyWith(
                    color: tab == item
                        ? Theme.of(context).colorScheme.onPrimary
                        : Theme.of(context).colorScheme.onSurface,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, bounds) {
              final width = math.max(590.0, bounds.maxWidth);
              return Scrollbar(
                controller: horizontal,
                thumbVisibility: width > bounds.maxWidth,
                child: SingleChildScrollView(
                  controller: horizontal,
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: width,
                    child: Column(
                      children: [
                        _row(
                          tab == RequestTab.dns
                              ? ['Тип', 'Домен', 'Резолвер', '', '']
                              : [
                                  'Источник',
                                  'Цель',
                                  'Выход',
                                  'Загрузка',
                                  'Отдача',
                                ],
                          header: true,
                        ),
                        if (entries.isNotEmpty)
                          SizedBox(
                            height: math.min(entries.length * 38.0, 306.0),
                            child: ListView.builder(
                              primary: false,
                              key: ValueKey(tab),
                              itemExtent: 38,
                              itemCount: entries.length,
                              itemBuilder: (context, index) {
                                final item = entries[index];
                                return _row([
                                  item.origin,
                                  item.target,
                                  item.outbound,
                                  if (tab == RequestTab.dns)
                                    ''
                                  else
                                    formatBytes(item.download),
                                  if (tab == RequestTab.dns)
                                    ''
                                  else
                                    formatBytes(item.upload),
                                ], alternate: index.isEven);
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 23, horizontal: 8),
              child: Text(
                stats.connected
                    ? switch (tab) {
                        RequestTab.active => 'Активных соединений пока нет.',
                        RequestTab.recent =>
                          'Ядро ещё не зарегистрировало запросов.',
                        RequestTab.dns =>
                          'Ядро ещё не зарегистрировало DNS-запросов.',
                      }
                    : 'Данные появятся после подключения.',
                style: caption,
                textAlign: TextAlign.center,
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(
    List<String> cells, {
    bool header = false,
    bool alternate = false,
  }) {
    const widths = [4, 6, 4, 2, 2];
    return Material(
      color: header
          ? Theme.of(context).colorScheme.surfaceContainerHighest
          : alternate
          ? Theme.of(context).colorScheme.surfaceContainerHigh
          : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            for (final (index, value) in cells.indexed)
              Expanded(
                flex: widths[index],
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: Tooltip(
                    message: value,
                    child: Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: index >= 3 ? TextAlign.end : TextAlign.start,
                      style: header
                          ? fieldLabel.copyWith(
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            )
                          : index >= 3
                          ? mono
                          : const TextStyle(fontSize: 13),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
