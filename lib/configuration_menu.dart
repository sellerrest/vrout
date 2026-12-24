import 'package:material_ui/material_ui.dart';

import 'configurations.dart';
import 'glass_surface.dart';

enum ConfigurationAction {
  create('Новая конфигурация', Icons.add_rounded),
  duplicate('Создать копию', Icons.copy_rounded),
  rename('Переименовать', Icons.edit_outlined),
  remove('Удалить', Icons.delete_outline_rounded);

  const ConfigurationAction(this.label, this.icon);
  final String label;
  final IconData icon;
}

class ConfigurationMenu extends StatefulWidget {
  const ConfigurationMenu({
    super.key,
    required this.configurations,
    required this.enabled,
    required this.onSelect,
    required this.onAction,
    this.compact = false,
  });

  final RoutingConfigurations configurations;
  final bool enabled;
  final bool compact;
  final ValueChanged<String> onSelect;
  final void Function(ConfigurationAction action, [String? id]) onAction;

  @override
  State<ConfigurationMenu> createState() => _ConfigurationMenuState();
}

class _ConfigurationMenuState extends State<ConfigurationMenu> {
  final menu = MenuController();
  final focus = FocusNode();

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  Widget actionButton(ConfigurationAction action, VoidCallback? onPressed) =>
      MenuItemButton(
        leadingIcon: Icon(action.icon, size: 19),
        onPressed: onPressed,
        child: Text(action.label, maxLines: 2, overflow: TextOverflow.ellipsis),
      );

  Widget menuPanel(double width, Widget child) => SizedBox(
    width: width,
    child: LiquidGlassLens(
      radius: 16,
      role: GlassRole.menu,
      child: Material(
        type: MaterialType.transparency,
        child: Padding(padding: const EdgeInsets.all(5), child: child),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final colors = Theme.of(context).colorScheme;
      final configurations = widget.configurations;
      final selected = configurations.selected;
      return MenuAnchor(
        controller: menu,
        childFocusNode: focus,
        alignmentOffset: const Offset(0, 6),
        consumeOutsideTap: true,
        style: glassMenuStyle,
        menuChildren: [
          menuPanel(
            bounds.maxWidth,
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * .40,
                  ),
                  child: SingleChildScrollView(
                    primary: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final item in configurations.items)
                          Row(
                            children: [
                              Expanded(
                                child: MenuItemButton(
                                  leadingIcon: Icon(
                                    item.id == selected.id
                                        ? Icons.check_rounded
                                        : Icons.layers_outlined,
                                    size: 19,
                                  ),
                                  style: MenuItemButton.styleFrom(
                                    foregroundColor: item.id == selected.id
                                        ? colors.primary
                                        : colors.onSurface,
                                  ),
                                  onPressed: () {
                                    if (item.id != selected.id) {
                                      widget.onSelect(item.id);
                                    }
                                  },
                                  child: Text(
                                    item.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                              MenuAnchor(
                                style: glassMenuStyle,
                                menuChildren: [
                                  menuPanel(
                                    190,
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        for (final action in [
                                          ConfigurationAction.duplicate,
                                          ConfigurationAction.rename,
                                          ConfigurationAction.remove,
                                        ])
                                          actionButton(
                                            action,
                                            action ==
                                                        ConfigurationAction
                                                            .remove &&
                                                    configurations
                                                            .items
                                                            .length ==
                                                        1
                                                ? null
                                                : () {
                                                    menu.close();
                                                    widget.onAction(
                                                      action,
                                                      item.id,
                                                    );
                                                  },
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                                builder: (context, actions, _) => IconButton(
                                  tooltip: 'Действия · ${item.name}',
                                  icon: const Icon(
                                    Icons.more_vert_rounded,
                                    size: 19,
                                  ),
                                  onPressed: () => actions.isOpen
                                      ? actions.close()
                                      : actions.open(),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 9),
                actionButton(
                  ConfigurationAction.create,
                  () => widget.onAction(ConfigurationAction.create),
                ),
              ],
            ),
          ),
        ],
        builder: (context, controller, _) => Tooltip(
          message: 'Переключить конфигурацию · ${selected.name}',
          child: LiquidGlassLens(
            radius: 13,
            role: GlassRole.menu,
            solidColor: controller.isOpen ? null : colors.surfaceContainer,
            child: TextButton(
              key: const ValueKey('configuration-menu'),
              focusNode: focus,
              onPressed: !widget.enabled
                  ? null
                  : () => controller.isOpen
                        ? controller.close()
                        : controller.open(),
              style: TextButton.styleFrom(
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 11),
                minimumSize: const Size(0, 44),
                foregroundColor: colors.onSurface,
                side: controller.isOpen
                    ? null
                    : BorderSide(
                        color: widget.enabled
                            ? colors.outline
                            : colors.outlineVariant,
                      ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.layers_outlined, size: 20),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!widget.compact)
                          Text(
                            'Конфигурация',
                            style: TextStyle(
                              color: colors.onSurfaceVariant,
                              fontSize: 11,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        Text(
                          selected.name,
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
                  Icon(
                    controller.isOpen
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: colors.onSurfaceVariant,
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
