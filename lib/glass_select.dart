import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'glass_surface.dart';

class GlassSelect<T> extends StatefulWidget {
  const GlassSelect({
    super.key,
    this.initialValue,
    this.decoration = const InputDecoration(),
    required this.items,
    required this.onChanged,
    this.validator,
  });

  final T? initialValue;
  final InputDecoration decoration;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;
  final FormFieldValidator<T>? validator;

  @override
  State<GlassSelect<T>> createState() => _GlassSelectState<T>();
}

class _GlassSelectState<T> extends State<GlassSelect<T>> {
  final focus = FocusNode();

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  void menuChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final media = MediaQuery.of(context);
    final maxHeight = math.max(
      90.0,
      math.min(300.0, (media.size.height - media.viewInsets.bottom) * .44),
    );
    final enabled = widget.items.any((item) => item.enabled);
    return FormField<T>(
      initialValue: widget.initialValue,
      validator: widget.validator,
      builder: (field) {
        final selected = widget.items
            .where((item) => item.value == field.value)
            .firstOrNull;
        return LayoutBuilder(
          builder: (context, bounds) => MenuAnchor(
            childFocusNode: focus,
            consumeOutsideTap: true,
            alignmentOffset: const Offset(0, 7),
            onOpen: menuChanged,
            onClose: menuChanged,
            style: glassMenuStyle,
            menuChildren: [
              SizedBox(
                width: bounds.maxWidth,
                child: LiquidGlassLens(
                  radius: 16,
                  role: GlassRole.menu,
                  child: Material(
                    type: MaterialType.transparency,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: maxHeight),
                      child: SingleChildScrollView(
                        primary: false,
                        padding: const EdgeInsets.all(5),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final item in widget.items)
                              MenuItemButton(
                                style: MenuItemButton.styleFrom(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  minimumSize: const Size(0, 42),
                                  foregroundColor: item == selected
                                      ? colors.primary
                                      : colors.onSurface,
                                  backgroundColor: item == selected
                                      ? colors.primary.withValues(alpha: .13)
                                      : null,
                                ),
                                trailingIcon: item == selected
                                    ? const Icon(Icons.check_rounded, size: 17)
                                    : null,
                                onPressed: !item.enabled
                                    ? null
                                    : () {
                                        field.didChange(item.value);
                                        widget.onChanged(item.value);
                                      },
                                child: item.child,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            builder: (context, controller, _) => ListenableBuilder(
              listenable: focus,
              builder: (context, _) => TextButton(
                focusNode: focus,
                onPressed: !enabled
                    ? null
                    : () {
                        if (controller.isOpen) {
                          controller.close();
                        } else {
                          controller.open();
                        }
                      },
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                child: InputDecorator(
                  isEmpty: selected == null,
                  isFocused: focus.hasFocus || controller.isOpen,
                  decoration: widget.decoration.copyWith(
                    enabled: enabled,
                    errorText: field.errorText,
                    suffixIcon: Icon(
                      controller.isOpen
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 20,
                    ),
                  ),
                  child: DefaultTextStyle(
                    style: theme.textTheme.bodyLarge!.copyWith(
                      color: colors.onSurface,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    child: selected?.child ?? const SizedBox(height: 19),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
