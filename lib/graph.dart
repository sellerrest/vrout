import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'routing.dart';
import 'theme.dart';

const fallbackId = 'fallback';
const localNetworkId = 'local-network';
const _tunId = 'input-tun';
const _systemId = 'input-system';
const _localId = 'input-local';
const _inputIds = [_tunId, _systemId, _localId];
const _inputWidth = 224.0;
const _ruleWidth = 238.0;
const _outputWidth = 226.0;

String outputTitle(RouteTarget target) => switch (target.kind) {
  'VPN' => serverLabel(target.node).title,
  'REJECT' => 'Блок выход',
  _ => 'Прямой выход',
};

final _flagPattern = RegExp(
  r'[\u{1F1E6}-\u{1F1FF}]{2}|'
  r'\u{1F3F4}[\u{E0061}-\u{E007A}]+\u{E007F}|'
  r'\u{1F3F3}\uFE0F?\u200D[\u{1F308}\u26A7]\uFE0F?|'
  r'\u{1F3F4}\u200D\u2620\uFE0F?|[\u{1F3F3}\u{1F3F4}\u{1F6A9}]\uFE0F?',
  unicode: true,
);

({String title, String? flag}) serverLabel(String name) {
  final flag = _flagPattern.firstMatch(name)?.group(0);
  if (flag == null) return (title: name, flag: null);
  final title = name
      .replaceAll(_flagPattern, '')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim();
  return (title: title.isEmpty ? 'Сервер VPN' : title, flag: flag);
}

bool _sameScene(Routing a, Routing b) =>
    listEquals(
      a.inbounds.map((inbound) => inbound.id).toList(),
      b.inbounds.map((inbound) => inbound.id).toList(),
    ) &&
    setEquals(
      a.rules.map((rule) => rule.id).toSet(),
      b.rules.map((rule) => rule.id).toSet(),
    ) &&
    listEquals(
      a.graphTargets.map((target) => target.key).toList(),
      b.graphTargets.map((target) => target.key).toList(),
    );

double _tunHeight(double height) => height * 2 + 4;

Map<String, math.Point<double>> scenePositions(
  Routing routing, {
  double height = 64,
}) {
  const ruleX = 418.0;
  const outputX = 844.0;
  final inputStep = height + 28;
  final ruleStep = height + 24;
  final inputTop =
      -(_tunHeight(height) + (2 + routing.inbounds.length) * inputStep) / 2;
  final ruleTop = -(height + (routing.rules.length + 2) * ruleStep) / 2;
  final targets = routing.graphTargets;
  final outputTop = -(height + (targets.length - 1) * inputStep) / 2;
  final systemY = inputTop + _tunHeight(height) + 28;
  return {
    _tunId: math.Point(0, inputTop),
    _systemId: math.Point(0, systemY),
    _localId: math.Point(0, systemY + inputStep),
    for (final (index, inbound) in routing.inbounds.indexed)
      inbound.coreName: math.Point(0, systemY + (index + 2) * inputStep),
    dnsRuleId: math.Point(ruleX, ruleTop),
    localNetworkId: math.Point(ruleX, ruleTop + ruleStep),
    for (final (index, rule) in routing.rules.indexed)
      rule.id: math.Point(ruleX, ruleTop + (index + 2) * ruleStep),
    fallbackId: math.Point(
      ruleX,
      ruleTop + (routing.rules.length + 2) * ruleStep,
    ),
    for (final (index, target) in targets.indexed)
      target.key: math.Point(outputX, outputTop + index * inputStep),
  };
}

class RouteGraph extends StatefulWidget {
  const RouteGraph({
    super.key,
    required this.routing,
    required this.onConnect,
    required this.onEdit,
    required this.onMoveRule,
    required this.onRemove,
    required this.onInputs,
    required this.onAddInbound,
    required this.onAddRule,
    required this.onAddOutput,
    required this.onEditInbound,
    required this.onRemoveInbound,
    required this.onTunToggle,
    required this.onSystemProxyToggle,
    required this.onDnsSettings,
    required this.onPing,
    required this.delays,
    required this.pinging,
    this.ruleIcons = const {},
  });

  final Routing routing;
  final ValueChanged<RouteTarget> onRemove, onPing;
  final void Function(String id, RouteTarget target) onConnect;
  final ValueChanged<RouteRule> onEdit;
  final void Function(RouteRule rule, int delta)? onMoveRule;
  final VoidCallback onInputs;
  final VoidCallback? onAddInbound, onAddRule, onAddOutput;
  final ValueChanged<ProxyInbound> onEditInbound, onRemoveInbound;
  final VoidCallback? onTunToggle, onSystemProxyToggle;
  final VoidCallback onDnsSettings;
  final Map<String, int?> delays;
  final Map<String, Uint8List> ruleIcons;
  final Set<String> pinging;

  @override
  State<RouteGraph> createState() => _RouteGraphState();
}

class _RouteGraphState extends State<RouteGraph> {
  final focus = FocusNode();
  double? scale;
  Offset? offset;
  Offset? cursor;
  String? connecting;
  String? hoveredRule;
  ({String id, int from, int to, double startY})? ruleDrag;
  bool panning = false;

  @override
  void didUpdateWidget(covariant RouteGraph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameScene(oldWidget.routing, widget.routing)) {
      scale = null;
      offset = null;
      ruleDrag = null;
      if (connecting != fallbackId &&
          connecting != dnsRuleId &&
          !widget.routing.rules.any((rule) => rule.id == connecting)) {
        connecting = null;
        cursor = null;
      }
    }
  }

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  void selectRule(String id) {
    focus.requestFocus();
    setState(() {
      connecting = connecting == id ? null : id;
      cursor = null;
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final viewport = box.biggest;
      if (viewport.isEmpty) return const SizedBox.shrink();
      final drag = ruleDrag;
      final rules = [...widget.routing.rules];
      if (drag != null && drag.from != drag.to) {
        rules.insert(drag.to, rules.removeAt(drag.from));
      }
      final inbounds = widget.routing.inbounds;
      final outputs = widget.routing.graphTargets;
      final height = math.max(
        64.0,
        MediaQuery.textScalerOf(context).scale(31) * 1.35 + 18,
      );
      final placements = scenePositions(
        widget.routing.copyWith(rules: rules),
        height: height,
      );
      final sizes = {
        for (final id in [
          ..._inputIds,
          ...inbounds.map((item) => item.coreName),
        ])
          id: Size(_inputWidth, id == _tunId ? _tunHeight(height) : height),
        for (final id in [
          localNetworkId,
          dnsRuleId,
          ...rules.map((rule) => rule.id),
          fallbackId,
        ])
          id: Size(_ruleWidth, height),
        for (final target in outputs) target.key: Size(_outputWidth, height),
      };

      Offset point(String id) {
        final position = placements[id]!;
        return Offset(position.x, position.y);
      }

      var area = Rect.zero;
      for (final entry in sizes.entries) {
        final rect = point(entry.key) & entry.value;
        area = area.isEmpty ? rect : area.expandToInclude(rect);
      }
      final fitScale = math
          .min(
            math.max(10, viewport.width - 56) / area.width,
            math.max(10, viewport.height - 100) / area.height,
          )
          .clamp(.025, 1.75);
      final zoom = scale ?? fitScale;
      final camera =
          offset ?? viewport.center(const Offset(0, -12)) - area.center * zoom;
      Offset screen(Offset position) => camera + position * zoom;
      void zoomAt(Offset anchor, double factor) {
        final next = (zoom * factor).clamp(math.min(.06, zoom), 4.0).toDouble();
        setState(() {
          offset = anchor - (anchor - camera) * next / zoom;
          scale = next;
        });
      }

      void centerAll() => setState(() {
        scale = null;
        offset = null;
      });

      Offset port(String id, {bool outgoing = false}) {
        final size = sizes[id]!;
        return point(id) + Offset(outgoing ? size.width : 0, size.height / 2);
      }

      final tun = widget.routing.tun;
      final system = widget.routing.systemProxy;
      final connector = Offset(
        math.max(
              port(_tunId, outgoing: true).dx,
              port(_localId, outgoing: true).dx,
            ) +
            74,
        (port(localNetworkId).dy + port(fallbackId).dy) / 2,
      );
      final tunBranch = screen(port(_tunId, outgoing: true));
      final tunLineColor = tun ? Palette.routeLine : Palette.red;
      final edges = <GraphEdge>[
        GraphEdge(
          tunBranch,
          screen(connector),
          tun,
          arrow: false,
          color: tunLineColor,
        ),
        for (final id in [_localId, ...inbounds.map((item) => item.coreName)])
          GraphEdge(
            screen(port(id, outgoing: true)),
            screen(connector),
            true,
            arrow: false,
          ),
        GraphEdge(
          screen(point(_systemId) + Offset(_inputWidth / 2, height)),
          screen(point(_localId) + const Offset(_inputWidth / 2, 0)),
          system,
          axis: Axis.vertical,
          color: system ? Palette.routeLine : Palette.red,
        ),
        GraphEdge(tunBranch, screen(port(dnsRuleId)), tun, color: tunLineColor),
      ];
      final routes = {
        localNetworkId: (target: RouteTarget.direct, enabled: true),
        for (final rule in rules)
          rule.id: (target: rule.target, enabled: rule.enabled),
        fallbackId: (target: widget.routing.fallback, enabled: true),
        dnsRuleId: (target: widget.routing.effectiveDnsTarget, enabled: true),
      };
      final outputKeys = outputs.map((target) => target.key).toSet();
      for (final entry in routes.entries) {
        final outlet = screen(port(entry.key, outgoing: true));
        if (entry.key != dnsRuleId) {
          edges.add(
            GraphEdge(
              screen(connector),
              screen(port(entry.key)),
              entry.value.enabled,
            ),
          );
        }
        if (connecting == entry.key) {
          edges.add(
            GraphEdge(
              outlet,
              cursor ?? outlet + const Offset(34, 0),
              true,
              live: true,
            ),
          );
        }
        final showRoute =
            connecting != entry.key || (entry.key == dnsRuleId && !tun);
        if (showRoute && outputKeys.contains(entry.value.target.key)) {
          edges.add(
            GraphEdge(
              outlet,
              screen(port(entry.value.target.key)),
              entry.value.enabled,
            ),
          );
        }
      }

      Widget node(String id, Widget child) {
        final position = screen(point(id));
        final size = sizes[id]!;
        final rect = position & (size * zoom);
        if (!rect.overlaps(Offset.zero & viewport)) {
          return const SizedBox.shrink();
        }
        return Positioned(
          key: ValueKey(id),
          left: rect.left,
          top: rect.top,
          width: rect.width,
          height: rect.height,
          child: FittedBox(
            fit: BoxFit.fill,
            child: SizedBox.fromSize(size: size, child: child),
          ),
        );
      }

      Widget addButton(String lastNode, String label, VoidCallback? onPress) {
        const diameter = 36.0;
        final size = sizes[lastNode]!;
        final center = screen(
          point(lastNode) + Offset(size.width / 2, size.height),
        );
        final rect = Rect.fromLTWH(
          center.dx - diameter / 2,
          center.dy + 10,
          diameter,
          diameter,
        );
        if (!rect.overlaps(Offset.zero & viewport)) {
          return const SizedBox.shrink();
        }
        return Positioned.fromRect(
          rect: rect,
          child: Material(
            color: Palette.surface,
            shape: const CircleBorder(
              side: BorderSide(color: Palette.controlBorder),
            ),
            clipBehavior: Clip.antiAlias,
            child: IconButton(
              tooltip: label,
              onPressed: onPress,
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.add_rounded, size: 19),
            ),
          ),
        );
      }

      Widget priorityGrip(RouteRule rule) {
        final moving = ruleDrag?.id == rule.id;
        return SizedBox(
          width: 28,
          height: 34,
          child: Opacity(
            opacity: hoveredRule == rule.id || moving ? 1 : 0,
            alwaysIncludeSemantics: true,
            child: Tooltip(
              message: 'Изменить приоритет',
              excludeFromSemantics: true,
              child: MouseRegion(
                cursor: moving
                    ? SystemMouseCursors.grabbing
                    : SystemMouseCursors.grab,
                child: GestureDetector(
                  key: ValueKey('priority-grip-${rule.id}'),
                  excludeFromSemantics: true,
                  behavior: HitTestBehavior.opaque,
                  dragStartBehavior: DragStartBehavior.down,
                  onVerticalDragStart: (details) => setState(() {
                    final index = widget.routing.rules.indexOf(rule);
                    ruleDrag = (
                      id: rule.id,
                      from: index,
                      to: index,
                      startY: details.globalPosition.dy,
                    );
                    connecting = null;
                    cursor = null;
                  }),
                  onVerticalDragUpdate: (details) {
                    final active = ruleDrag;
                    if (active == null) return;
                    final shift =
                        (details.globalPosition.dy - active.startY) /
                        ((height + 24) * zoom);
                    final to = (active.from + shift.round()).clamp(
                      0,
                      rules.length - 1,
                    );
                    if (to == active.to) return;
                    setState(
                      () => ruleDrag = (
                        id: active.id,
                        from: active.from,
                        to: to,
                        startY: active.startY,
                      ),
                    );
                  },
                  onVerticalDragEnd: (_) {
                    final active = ruleDrag;
                    setState(() => ruleDrag = null);
                    if (active != null && active.to != active.from) {
                      widget.onMoveRule?.call(rule, active.to - active.from);
                    }
                  },
                  onVerticalDragCancel: () => setState(() => ruleDrag = null),
                  child: Icon(
                    Icons.drag_indicator_rounded,
                    size: 20,
                    color: moving ? Palette.accent : Palette.muted,
                  ),
                ),
              ),
            ),
          ),
        );
      }

      Widget input(
        String id,
        IconData icon,
        String name,
        String state,
        bool selected,
        VoidCallback? onTap, {
        Widget? details,
        Widget? action,
      }) => node(
        id,
        GraphNode(
          height: height,
          icon: icon,
          title: name,
          subtitle: state,
          color: selected ? Palette.green : Palette.red,
          tint: selected ? Palette.greenWash : Palette.redWash,
          status: true,
          onTap: onTap,
          details: details,
          action: action,
        ),
      );

      Widget output(RouteTarget target) {
        final isBlock = target.kind == 'REJECT';
        final checked = widget.delays.containsKey(target.key);
        final active = widget.pinging.contains(target.key);
        final latency = widget.delays[target.key];
        final profile = widget.routing.profiles
            .where((item) => item.id == target.profile)
            .firstOrNull;
        final state = active
            ? 'Проверяется…'
            : checked
            ? latency == null
                  ? 'Нет ответа'
                  : '$latency мс'
            : target.isVpn
            ? profile?.name ?? 'Сервер недоступен'
            : target.kind;
        return node(
          target.key,
          GraphNode(
            height: height,
            icon: target.isVpn
                ? Icons.dns_outlined
                : isBlock
                ? Icons.block_rounded
                : Icons.north_east_rounded,
            title: outputTitle(target),
            subtitle: state,
            color: target.isVpn
                ? Palette.accent
                : isBlock
                ? Palette.red
                : Palette.green,
            tint: target.isVpn
                ? Palette.accentWash
                : isBlock
                ? Palette.redWash
                : Palette.greenWash,
            flag: target.isVpn ? serverLabel(target.node).flag : null,
            acceptsLink: connecting != null && widget.routing.available(target),
            onTap: connecting != null && widget.routing.available(target)
                ? () {
                    widget.onConnect(connecting!, target);
                    setState(() => connecting = null);
                  }
                : null,
            action: target.isVpn
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Измерить задержку',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.speed_rounded, size: 16),
                        onPressed: active || !widget.routing.available(target)
                            ? null
                            : () => widget.onPing(target),
                      ),
                      IconButton(
                        tooltip: 'Убрать ${outputTitle(target)} со схемы',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close_rounded, size: 16),
                        onPressed: () => widget.onRemove(target),
                      ),
                    ],
                  )
                : null,
          ),
        );
      }

      return Focus(
        focusNode: focus,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.escape &&
              connecting != null) {
            setState(() {
              connecting = null;
              cursor = null;
            });
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerSignal: (event) {
            if (event is PointerScrollEvent && event.scrollDelta.dy != 0) {
              GestureBinding.instance.pointerSignalResolver.register(
                event,
                (_) => zoomAt(
                  event.localPosition,
                  math.exp(-event.scrollDelta.dy / 460),
                ),
              );
            }
          },
          child: MouseRegion(
            onHover: (event) {
              if (connecting != null) {
                setState(() => cursor = event.localPosition);
              }
            },
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned.fill(
                  child: MouseRegion(
                    cursor: panning
                        ? SystemMouseCursors.grabbing
                        : SystemMouseCursors.grab,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanStart: (_) => setState(() {
                        panning = true;
                        offset = camera;
                        scale = zoom;
                      }),
                      onPanUpdate: (event) => setState(() {
                        offset = offset! + event.delta;
                        if (connecting != null && cursor != null) {
                          cursor = cursor! + event.delta;
                        }
                      }),
                      onPanEnd: (_) => setState(() => panning = false),
                      onPanCancel: () => setState(() => panning = false),
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          gradient: RadialGradient(
                            center: Alignment(0, -.2),
                            radius: .8,
                            colors: [Palette.canvasCenter, Palette.canvas],
                          ),
                        ),
                        child: CustomPaint(painter: GridPaint(camera, zoom)),
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: GraphPaint(
                        edges,
                        junction: screen(connector),
                        zoom: zoom,
                      ),
                    ),
                  ),
                ),
                input(
                  _tunId,
                  Icons.shield_outlined,
                  'Клиент TUN',
                  widget.routing.tun ? 'Сетевой адаптер' : 'Выключен',
                  widget.routing.tun,
                  widget.onTunToggle,
                  details: _TunDnsDetails(height: height + 4, enabled: tun),
                ),
                input(
                  _systemId,
                  Icons.language_rounded,
                  'Системный прокси',
                  widget.routing.systemProxy ? 'Прокси Windows' : 'Выключен',
                  widget.routing.systemProxy,
                  widget.onSystemProxyToggle,
                ),
                input(
                  _localId,
                  Icons.lan_outlined,
                  'Локальный порт',
                  '127.0.0.1:${widget.routing.port}',
                  true,
                  widget.onInputs,
                ),
                for (final inbound in inbounds)
                  input(
                    inbound.coreName,
                    inbound.protocol == InboundProtocol.http
                        ? Icons.language_rounded
                        : Icons.lan_outlined,
                    inbound.name,
                    '${inbound.protocol.label} · ${inbound.endpoint}',
                    true,
                    () => widget.onEditInbound(inbound),
                    action: IconButton(
                      tooltip: 'Удалить вход ${inbound.name}',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close_rounded, size: 16),
                      onPressed: () => widget.onRemoveInbound(inbound),
                    ),
                  ),
                node(
                  dnsRuleId,
                  GraphNode(
                    height: height,
                    icon: Icons.dns_outlined,
                    title: RuleKind.dns.label,
                    subtitle: tun ? 'TCP и UDP · порт 53' : 'TUN отключен',
                    selected: connecting == dnsRuleId,
                    color: tun ? Palette.green : Palette.red,
                    tint: tun ? Palette.greenWash : Palette.redWash,
                    status: true,
                    onTap: () => selectRule(dnsRuleId),
                    action: IconButton(
                      tooltip: 'Настройки DNS',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.settings_outlined, size: 17),
                      onPressed: widget.onDnsSettings,
                    ),
                  ),
                ),
                node(
                  localNetworkId,
                  GraphNode(
                    height: height,
                    icon: Icons.lan_outlined,
                    title: 'Локальная сеть',
                    subtitle: 'Локальные IPv4 и IPv6',
                    color: Palette.green,
                    tint: Palette.greenWash,
                  ),
                ),
                for (final rule in widget.routing.rules)
                  node(
                    rule.id,
                    MouseRegion(
                      onEnter: (_) => setState(() => hoveredRule = rule.id),
                      onExit: (_) {
                        if (mounted && hoveredRule == rule.id) {
                          setState(() => hoveredRule = null);
                        }
                      },
                      child: GraphNode(
                        height: height,
                        icon: Icons.alt_route_rounded,
                        image: rule.kind == RuleKind.ready
                            ? widget.ruleIcons[rule.value]
                            : null,
                        title: widget.routing.ruleTitle(rule),
                        subtitle: widget.routing.ruleSubtitle(rule),
                        selected:
                            connecting == rule.id || ruleDrag?.id == rule.id,
                        color: rule.enabled ? Palette.accent : Palette.muted,
                        tint: rule.enabled ? Palette.accentWash : Palette.hover,
                        onTap: () => selectRule(rule.id),
                        action: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (widget.onMoveRule != null && rules.length > 1)
                              priorityGrip(rule),
                            IconButton(
                              tooltip:
                                  'Редактировать ${widget.routing.ruleTitle(rule)}',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.edit_outlined, size: 17),
                              onPressed: () => widget.onEdit(rule),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                node(
                  fallbackId,
                  GraphNode(
                    height: height,
                    icon: Icons.alt_route_rounded,
                    title: 'Весь трафик',
                    subtitle: rules.isEmpty ? 'MATCH' : 'Остальные соединения',
                    selected: connecting == fallbackId,
                    color: Palette.accent,
                    tint: Palette.accentWash,
                    onTap: () => selectRule(fallbackId),
                  ),
                ),
                for (final target in outputs) output(target),
                addButton(
                  inbounds.lastOrNull?.coreName ?? _localId,
                  'Добавить вход',
                  widget.onAddInbound,
                ),
                addButton(fallbackId, 'Добавить правило', widget.onAddRule),
                addButton(
                  outputs.last.key,
                  'Добавить выход',
                  widget.onAddOutput,
                ),
                PositionedDirectional(
                  start: 13,
                  bottom: 12,
                  child: Material(
                    color: Palette.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                      side: const BorderSide(color: Palette.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Уменьшить масштаб',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.remove_rounded, size: 17),
                          onPressed: () =>
                              zoomAt(viewport.center(Offset.zero), .82),
                        ),
                        Tooltip(
                          message: 'Показать всю схему',
                          child: TextButton(
                            onPressed: centerAll,
                            child: Text(
                              '${(zoom * 100).round()}%',
                              style: mono,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Увеличить масштаб',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.add_rounded, size: 17),
                          onPressed: () =>
                              zoomAt(viewport.center(Offset.zero), 1.22),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class GraphNode extends StatelessWidget {
  const GraphNode({
    super.key,
    required this.height,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.tint,
    this.selected = false,
    this.acceptsLink = false,
    this.status = false,
    this.onTap,
    this.action,
    this.flag,
    this.image,
    this.details,
  });
  final double height;
  final IconData icon;
  final String title, subtitle;
  final Color color, tint;
  final bool selected, acceptsLink, status;
  final VoidCallback? onTap;
  final Widget? action, details;
  final String? flag;
  final Uint8List? image;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: '$title · $subtitle',
    child: Material(
      color: selected
          ? Palette.accentWash
          : status
          ? Color.alphaBlend(tint.withValues(alpha: .28), Palette.raised)
          : Palette.raised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(11),
        side: BorderSide(
          color: selected || acceptsLink
              ? Palette.accent
              : status
              ? color.withValues(alpha: .53)
              : Palette.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          SizedBox(
            height: height,
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: onTap,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        children: [
                          if (image != null)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(9),
                              child: Image.memory(
                                image!,
                                width: 33,
                                height: 33,
                                gaplessPlayback: true,
                                errorBuilder: (_, _, _) =>
                                    IconTile(icon, color, tint, size: 33),
                              ),
                            )
                          else if (flag == null)
                            IconTile(icon, color, tint, size: 33)
                          else
                            ClipRRect(
                              borderRadius: BorderRadius.circular(9),
                              child: SizedBox.square(
                                dimension: 33,
                                child: Text(
                                  flag!,
                                  textScaler: TextScaler.noScaling,
                                  softWrap: false,
                                  style: const TextStyle(
                                    fontFamily: 'Vrout Flags',
                                    fontSize: 33,
                                    height: 1,
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: caption.copyWith(
                                    fontSize: 12,
                                    color: status ? color : null,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                ?action,
              ],
            ),
          ),
          ?details,
        ],
      ),
    ),
  );
}

class _TunDnsDetails extends StatelessWidget {
  const _TunDnsDetails({required this.height, required this.enabled});

  final double height;
  final bool enabled;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          const Divider(height: 1),
          Expanded(
            child: Row(
              children: [
                Icon(
                  Icons.shield_moon_outlined,
                  size: 18,
                  color: enabled ? Palette.green : Palette.red,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Перехват DNS',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        enabled ? 'Захватывает DNS-запросы' : 'Выключен',
                        style: caption.copyWith(fontSize: 12),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class GraphEdge {
  const GraphEdge(
    this.start,
    this.end,
    this.enabled, {
    this.live = false,
    this.arrow = true,
    this.axis = Axis.horizontal,
    this.color,
  });
  final Offset start, end;
  final bool enabled, live, arrow;
  final Axis axis;
  final Color? color;
}

class GridPaint extends CustomPainter {
  const GridPaint(this.origin, this.zoom);
  final Offset origin;
  final double zoom;

  @override
  void paint(Canvas canvas, Size size) {
    final spacing = (zoom * 21).clamp(14.0, 62.0);
    final dot = Paint()..color = Palette.dots;
    for (var x = origin.dx % spacing; x < size.width; x += spacing) {
      for (var y = origin.dy % spacing; y < size.height; y += spacing) {
        canvas.drawCircle(Offset(x, y), .72, dot);
      }
    }
  }

  @override
  bool shouldRepaint(covariant GridPaint old) =>
      old.origin != origin || old.zoom != zoom;
}

class GraphPaint extends CustomPainter {
  const GraphPaint(this.edges, {required this.junction, required this.zoom});
  final List<GraphEdge> edges;
  final Offset junction;
  final double zoom;

  @override
  void paint(Canvas canvas, Size size) {
    final viewport = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = math.max(.75, 1.65 * zoom);
    for (final edge in edges) {
      paint.color =
          edge.color ??
          (edge.live
              ? Palette.accent
              : edge.enabled
              ? Palette.routeLine
              : Palette.inactiveRouteLine);
      final delta = edge.end - edge.start;
      final vertical =
          edge.axis == Axis.vertical ||
          (edge.live && delta.dx.abs() < delta.dy.abs() * .5);
      final travel = vertical ? delta.dy : delta.dx;
      final direction = vertical
          ? Offset(0, travel.sign)
          : Offset(travel.sign, 0);
      final arrowScale = edge.arrow ? math.min(zoom, travel.abs() / 22) : 0.0;
      final tip = edge.end - direction * (3 * arrowScale);
      final tail = tip - direction * (12 * arrowScale);
      final span = (tail - edge.start) * .46;
      final bend = vertical ? Offset(0, span.dy) : Offset(span.dx, 0);
      final from = edge.start + bend;
      final to = tail - bend;
      final path = Path()
        ..moveTo(edge.start.dx, edge.start.dy)
        ..cubicTo(from.dx, from.dy, to.dx, to.dy, tail.dx, tail.dy)
        ..lineTo(tip.dx, tip.dy);
      if (!path.getBounds().inflate(8 * zoom).overlaps(viewport)) continue;
      if (edge.enabled) {
        canvas.drawPath(path, paint);
      } else {
        final metric = path.computeMetrics().firstOrNull;
        if (metric == null) continue;
        for (var end = metric.length; end > 0; end -= 11 * zoom) {
          canvas.drawPath(
            metric.extractPath(math.max(0, end - 6 * zoom), end),
            paint,
          );
        }
      }
      if (arrowScale > 0) {
        final middle = tip - direction * (8 * arrowScale);
        final wing = Offset(-direction.dy, direction.dx) * (4.4 * arrowScale);
        final left = middle - wing;
        final right = middle + wing;
        final arrow = Path()
          ..moveTo(left.dx, left.dy)
          ..lineTo(tip.dx, tip.dy)
          ..lineTo(right.dx, right.dy);
        canvas.drawPath(arrow, paint);
      }
    }
    canvas.drawCircle(junction, 4.8 * zoom, Paint()..color = Palette.canvas);
    canvas.drawCircle(junction, 2.9 * zoom, Paint()..color = Palette.routeLine);
  }

  @override
  bool shouldRepaint(covariant GraphPaint old) =>
      old.edges != edges || old.junction != junction || old.zoom != zoom;
}
