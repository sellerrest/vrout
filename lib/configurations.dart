import 'routing.dart';

class RoutingConfiguration {
  const RoutingConfiguration(this.id, this.name, this.routing);

  final String id, name;
  final Routing routing;
}

class RoutingConfigurations {
  RoutingConfigurations._(List<RoutingConfiguration> items, this.selectedId)
    : items = List.unmodifiable(items);

  static const _sharedKeys = ['profiles', 'rulePresets', 'corePath'];
  final List<RoutingConfiguration> items;
  final String selectedId;

  factory RoutingConfigurations.initial(Routing routing) =>
      RoutingConfigurations._([
        RoutingConfiguration('default', 'Основная', routing),
      ], 'default');

  RoutingConfiguration get selected =>
      items.firstWhere((item) => item.id == selectedId);

  RoutingConfigurations select(String id) => RoutingConfigurations._(items, id);

  RoutingConfigurations add(
    String name, {
    String? copyOf,
    bool selectNew = true,
  }) {
    final previous = selected.routing;
    final routing = copyOf == null
        ? _withShared(
            Routing.initial().copyWith(
              port: previous.port,
              networkInterface: previous.networkInterface,
            ),
            previous,
          )
        : items.firstWhere((item) => item.id == copyOf).routing;
    var id = DateTime.now().microsecondsSinceEpoch;
    while (items.any((item) => item.id == '$id')) {
      id++;
    }
    return RoutingConfigurations._([
      ...items,
      RoutingConfiguration('$id', name, routing),
    ], selectNew ? '$id' : selectedId);
  }

  RoutingConfigurations rename(String name, {String? configurationId}) =>
      RoutingConfigurations._([
        for (final item in items)
          if (item.id == (configurationId ?? selectedId))
            RoutingConfiguration(item.id, name, item.routing)
          else
            item,
      ], selectedId);

  RoutingConfigurations remove(String id) {
    if (items.length <= 1) return this;
    final remaining = items.where((item) => item.id != id).toList();
    return RoutingConfigurations._(
      remaining,
      selectedId == id ? remaining.first.id : selectedId,
    );
  }

  RoutingConfigurations update(Routing routing) => RoutingConfigurations._([
    for (final item in items)
      RoutingConfiguration(
        item.id,
        item.name,
        item.id == selectedId ? routing : _withShared(item.routing, routing),
      ),
  ], selectedId);

  RoutingConfigurations mapRoutes(Routing Function(Routing) transform) =>
      RoutingConfigurations._([
        for (final item in items)
          RoutingConfiguration(item.id, item.name, transform(item.routing)),
      ], selectedId);

  static Routing _withShared(Routing routing, Routing shared) =>
      routing.copyWith(
        profiles: shared.profiles,
        rulePresets: shared.rulePresets,
        corePath: shared.corePath,
      );

  Map<String, dynamic> toJson() {
    final shared = selected.routing.toJson();
    return {
      'selectedConfiguration': selectedId,
      'shared': {for (final key in _sharedKeys) key: shared[key]},
      'configurations': [
        for (final item in items)
          {
            'id': item.id,
            'name': item.name,
            'routing': item.routing.toJson()
              ..removeWhere((key, _) => _sharedKeys.contains(key)),
          },
      ],
    };
  }

  factory RoutingConfigurations.fromJson(
    Map<String, dynamic> json, {
    void Function()? onRemovedOutput,
  }) {
    final raw = json['configurations'] as List?;
    if (raw == null) {
      return RoutingConfigurations.initial(
        Routing.fromJson(json, onRemovedOutput: onRemovedOutput),
      );
    }
    if (raw.isEmpty) throw const FormatException('No configurations');
    final shared = json['shared'] as Map<String, dynamic>;
    final items = raw.map((entry) {
      final item = entry as Map<String, dynamic>;
      return RoutingConfiguration(
        item['id'] as String,
        item['name'] as String,
        Routing.fromJson({
          ...item['routing'] as Map<String, dynamic>,
          ...shared,
        }, onRemovedOutput: onRemovedOutput),
      );
    }).toList();
    final selected = items
        .where((item) => item.id == json['selectedConfiguration'])
        .firstOrNull;
    return RoutingConfigurations._(items, (selected ?? items.first).id);
  }
}
