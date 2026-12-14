import 'package:flutter/material.dart';

import 'configurations.dart';
import 'theme.dart';

enum ConfigurationAction {
  create('Новая конфигурация', Icons.add_rounded),
  duplicate('Создать копию', Icons.copy_rounded),
  rename('Переименовать', Icons.edit_outlined),
  remove('Удалить', Icons.delete_outline_rounded);

  const ConfigurationAction(this.label, this.icon);
  final String label;
  final IconData icon;
}

class ConfigurationMenu extends StatelessWidget {
  const ConfigurationMenu({
    super.key,
    required this.configurations,
    required this.enabled,
    required this.onSelect,
    required this.onAction,
  });

  final RoutingConfigurations configurations;
  final bool enabled;
  final ValueChanged<String> onSelect;
  final void Function(ConfigurationAction action, [String? id]) onAction;

  Widget actionLabel(ConfigurationAction action) => Row(
    children: [
      Icon(action.icon, size: 19),
      const SizedBox(width: 14),
      Flexible(child: Text(action.label)),
    ],
  );

  @override
  Widget build(BuildContext context) => PopupMenuButton<Object>(
    key: const ValueKey('configuration-menu'),
    enabled: enabled,
    tooltip: 'Переключить конфигурацию · ${configurations.selected.name}',
    position: PopupMenuPosition.under,
    offset: const Offset(0, 6),
    constraints: const BoxConstraints(minWidth: 232, maxWidth: 322),
    onSelected: (value) {
      if (value is ConfigurationAction) {
        onAction(value);
      } else if (value is String && value != configurations.selectedId) {
        onSelect(value);
      }
    },
    itemBuilder: (context) => [
      for (final item in configurations.items)
        PopupMenuItem(
          value: item.id,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(
              item.id == configurations.selectedId
                  ? Icons.check_rounded
                  : Icons.layers_outlined,
              color: item.id == configurations.selectedId
                  ? Palette.accent
                  : Palette.muted,
              size: 19,
            ),
            title: Text(
              item.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            selected: item.id == configurations.selectedId,
            trailing: Builder(
              builder: (itemContext) => PopupMenuButton<ConfigurationAction>(
                key: ValueKey('configuration-actions-${item.id}'),
                tooltip: 'Действия · ${item.name}',
                icon: const Icon(Icons.more_vert_rounded, size: 19),
                padding: EdgeInsets.zero,
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                position: PopupMenuPosition.over,
                offset: Offset(
                  Directionality.of(itemContext) == TextDirection.ltr ? 52 : -52,
                  0,
                ),
                onSelected: (action) {
                  if (itemContext.mounted &&
                      ModalRoute.of(itemContext)?.isCurrent == true) {
                    Navigator.of(itemContext).pop();
                    onAction(action, item.id);
                  }
                },
                itemBuilder: (_) => [
                  for (final action in [
                    ConfigurationAction.duplicate,
                    ConfigurationAction.rename,
                    ConfigurationAction.remove,
                  ])
                    PopupMenuItem(
                      value: action,
                      enabled:
                          action != ConfigurationAction.remove ||
                          configurations.items.length > 1,
                      child: actionLabel(action),
                    ),
                ],
              ),
            ),
          ),
        ),
      const PopupMenuDivider(),
      PopupMenuItem(
        value: ConfigurationAction.create,
        child: actionLabel(ConfigurationAction.create),
      ),
    ],
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: enabled ? Palette.controlBorder : Palette.border,
        ),
        color: Palette.surface,
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(7, 5, 9, 5),
        child: Row(
          children: [
            const IconTile(
              Icons.layers_outlined,
              Palette.accent,
              Palette.accentWash,
              size: 34,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Конфигурация',
                    style: caption.copyWith(fontSize: 11),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    configurations.selected.name,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.expand_more_rounded,
              color: Palette.muted,
              size: 18,
            ),
          ],
        ),
      ),
    ),
  );
}
