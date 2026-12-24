import 'package:material_ui/material_ui.dart';

import 'app_preferences.dart';
import 'glass_surface.dart';
import 'theme.dart';
import 'vrout_dialog.dart';

enum ThemeColorRole {
  background('Фон', 'Background', Icons.crop_square_rounded),
  surface('Доп. фон', 'Secondary background', Icons.layers_outlined),
  elements('Элементы', 'Elements', Icons.palette_outlined);

  const ThemeColorRole(this.russian, this.english, this.icon);
  final String russian, english;
  final IconData icon;

  String label(BuildContext context) => uiText(context, russian, english);
}

String colorHex(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

class ThemeSettings extends StatelessWidget {
  const ThemeSettings({
    super.key,
    required this.preferences,
    required this.onChange,
    required this.onPickFont,
  });

  final AppPreferences preferences;
  final ValueChanged<AppPreferences> onChange;
  final VoidCallback onPickFont;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 12),
              child: Center(child: _ThemePreview(preferences: preferences)),
            ),
          ],
        ),
        const SizedBox(height: 27),
        SettingsGroup(
          heading: uiText(context, 'Цвета', 'Colors'),
          icon: Icons.palette_outlined,
          children: [
            _colorRow(context, ThemeColorRole.background, colors.surface),
            _colorRow(context, ThemeColorRole.surface, colors.surfaceContainer),
            _colorRow(context, ThemeColorRole.elements, preferences.seed),
            _accentSwatches(context),
          ],
        ),
        _choices(
          context,
          Icons.grid_on_rounded,
          'Фон панели',
          'Canvas pattern',
          [
            (CanvasPattern.dots, 'Точки', 'Dots', Icons.more_horiz_rounded),
            (CanvasPattern.grid, 'Клеточки', 'Grid', Icons.grid_on_rounded),
            (
              CanvasPattern.diagonal,
              'Диагонали',
              'Diagonal',
              Icons.line_style_rounded,
            ),
            (
              CanvasPattern.plain,
              'Без рисунка',
              'Plain',
              Icons.crop_square_rounded,
            ),
          ],
          preferences.canvasPattern,
          (value) => onChange(preferences.copyWith(canvasPattern: value)),
        ),
        _choices(
          context,
          Icons.layers_outlined,
          'Нижняя панель',
          'Bottom bar',
          [
            (
              DockPlacement.floating,
              'Плавающая',
              'Floating',
              Icons.space_dashboard_outlined,
            ),
            (
              DockPlacement.fixed,
              'Закреплённая',
              'Fixed',
              Icons.view_agenda_outlined,
            ),
          ],
          preferences.dock,
          (value) => onChange(preferences.copyWith(dock: value)),
        ),
        _choices(
          context,
          Icons.animation_rounded,
          'Анимация вкладок',
          'Tab animation',
          [
            (TabMotion.slide, 'Сдвиг', 'Slide', Icons.swipe_rounded),
            (TabMotion.fade, 'Растворение', 'Fade', Icons.gradient_rounded),
            (TabMotion.none, 'Нет', 'None', Icons.do_not_disturb_on_outlined),
          ],
          preferences.tabMotion,
          (value) => onChange(preferences.copyWith(tabMotion: value)),
        ),
        _choices(
          context,
          Icons.water_drop_outlined,
          'Жидкое стекло',
          'Liquid glass',
          [
            (GlassLevel.none, 'Нет', 'None', Icons.crop_square_rounded),
            (
              GlassLevel.standard,
              'Стандартный',
              'Standard',
              Icons.blur_on_rounded,
            ),
            (
              GlassLevel.maximum,
              'Максимум',
              'Maximum',
              Icons.blur_circular_rounded,
            ),
          ],
          preferences.glass,
          (value) => onChange(preferences.copyWith(glass: value)),
        ),
        const SizedBox(height: 27),
        SettingsGroup(
          heading: uiText(context, 'Боковая панель', 'Sidebar'),
          icon: Icons.view_sidebar_outlined,
          children: [
            SettingsRow(
              title: uiText(context, 'Размытие фона', 'Background blur'),
              trailing: Switch(
                value: preferences.sidebarBlur,
                onChanged: (value) =>
                    onChange(preferences.copyWith(sidebarBlur: value)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 27),
        SettingsGroup(
          heading: uiText(context, 'Шрифт', 'Font'),
          icon: Icons.text_fields_rounded,
          children: [
            SettingsRow(
              icon: Icons.text_fields_rounded,
              title: preferences.fontFamily,
              trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              onTap: onPickFont,
            ),
          ],
        ),
        const SizedBox(height: 27),
        SettingsGroup(
          heading: uiText(context, 'Масштаб текста', 'Text scale'),
          icon: Icons.format_size_rounded,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(
                      value: false,
                      label: Text(uiText(context, 'Как в системе', 'System')),
                    ),
                    ButtonSegment(
                      value: true,
                      label: Text(uiText(context, 'Вручную', 'Manual')),
                    ),
                  ],
                  showSelectedIcon: false,
                  selected: {preferences.textScale != null},
                  onSelectionChanged: (value) => onChange(
                    preferences.copyWith(
                      textScale: preferences.textScale ?? 1,
                      systemTextScale: !value.single,
                    ),
                  ),
                ),
              ),
            ),
            SettingsRow(
              icon: Icons.text_fields_rounded,
              title: uiText(context, 'Предпросмотр', 'Preview'),
              value: '${MediaQuery.textScalerOf(context).scale(100).round()}%',
            ),
            Slider(
              min: .85,
              max: 1.5,
              divisions: 13,
              value: preferences.textScale ?? 1,
              onChanged: preferences.textScale == null
                  ? null
                  : (value) => onChange(preferences.copyWith(textScale: value)),
            ),
          ],
        ),
      ],
    );
  }

  Widget _choices<T>(
    BuildContext context,
    IconData icon,
    String ru,
    String en,
    List<(T, String, String, IconData)> options,
    T selected,
    ValueChanged<T> change,
  ) => Padding(
    padding: const EdgeInsets.only(top: 27),
    child: SettingsGroup(
      heading: uiText(context, ru, en),
      icon: icon,
      children: [
        for (final (value, russian, english, glyph) in options)
          SettingsRow(
            icon: glyph,
            title: uiText(context, russian, english),
            selected: value == selected,
            trailing: value == selected
                ? const Icon(Icons.check_rounded, size: 21)
                : null,
            onTap: () => change(value),
          ),
      ],
    ),
  );

  Widget _colorRow(BuildContext context, ThemeColorRole role, Color color) {
    final title = role.label(context);
    return SettingsRow(
      icon: role.icon,
      title: title,
      value: colorHex(color),
      trailing: Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Theme.of(context).colorScheme.outline),
        ),
      ),
      onTap: () => _pickColor(context, role, color),
    );
  }

  Widget _accentSwatches(BuildContext context) => Padding(
    padding: const EdgeInsets.all(12),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (preferences.customAccent case final custom?)
          _swatch(
            context,
            custom,
            uiText(context, 'Свой цвет', 'Custom color'),
            () => _pickColor(context, ThemeColorRole.elements, custom),
          ),
        for (final preset in [
          AccentChoice.blue,
          AccentChoice.amethyst,
          AccentChoice.pink,
          AccentChoice.red,
          AccentChoice.orange,
          AccentChoice.amber,
          AccentChoice.emerald,
          AccentChoice.monochrome,
          AccentChoice.coral,
        ])
          _swatch(
            context,
            preset.color,
            preset.label,
            () => onChange(preferences.copyWith(accent: preset)),
          ),
        IconButton.filledTonal(
          tooltip: uiText(context, 'Добавить цвет', 'Add color'),
          onPressed: () =>
              _pickColor(context, ThemeColorRole.elements, preferences.seed),
          icon: const Icon(Icons.add_rounded),
        ),
      ],
    ),
  );

  Widget _swatch(
    BuildContext context,
    Color color,
    String label,
    VoidCallback onTap,
  ) {
    final active = preferences.seed == color;
    return Tooltip(
      message: label,
      child: Semantics(
        label: label,
        selected: active,
        button: true,
        child: InkResponse(
          onTap: onTap,
          radius: 22,
          child: Container(
            width: 42,
            height: 42,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: active ? color : Colors.transparent,
                width: 2,
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
              child: active
                  ? Icon(
                      Icons.check_rounded,
                      size: 18,
                      color: contrastingText(color),
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickColor(
    BuildContext context,
    ThemeColorRole role,
    Color color,
  ) async {
    final selection = await showVroutDialog<({Color? color})>(
      context: context,
      builder: (_) => _HexColorDialog(seed: color, role: role),
    );
    if (selection == null || !context.mounted) return;
    final picked = selection.color;
    onChange(switch (role) {
      ThemeColorRole.background => preferences.copyWith(
        backgroundColor: picked,
        resetBackground: picked == null,
      ),
      ThemeColorRole.surface => preferences.copyWith(
        surfaceColor: picked,
        resetSurface: picked == null,
      ),
      ThemeColorRole.elements => preferences.copyWith(
        customAccent: picked,
        resetAccent: picked == null,
        accent: picked == null ? AccentChoice.blue : null,
      ),
    });
  }
}

class SettingsGroup extends StatelessWidget {
  const SettingsGroup({
    super.key,
    this.heading,
    this.icon,
    this.action,
    this.background,
    required this.children,
  });
  final String? heading;
  final IconData? icon;
  final Widget? action;
  final Color? background;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (heading != null)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(4, 0, 3, 14),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 19, color: color.onSurfaceVariant),
                  const SizedBox(width: 11),
                ],
                Expanded(
                  child: Text(
                    heading!,
                    style: TextStyle(
                      color: color.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                ?action,
              ],
            ),
          ),
        Material(
          color: background ?? color.surfaceContainer,
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(23),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, child) in children.indexed) ...[
                if (index > 0)
                  const Divider(
                    height: 0,
                    thickness: 1,
                    indent: 14,
                    endIndent: 14,
                  ),
                child,
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.title,
    this.icon,
    this.value,
    this.trailing,
    this.selected = false,
    this.onTap,
  });

  static const height = 58.0;
  final String title;
  final IconData? icon;
  final String? value;
  final Widget? trailing;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final foreground = contrastingText(colors.surfaceContainer);
    final subdued = Color.alphaBlend(
      foreground.withValues(alpha: .72),
      colors.surfaceContainer,
    );
    return Semantics(
      selected: selected ? true : null,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15),
            child: LayoutBuilder(
              builder: (context, bounds) => Row(
                children: [
                  if (icon case final glyph?) ...[
                    SizedBox(
                      width: 22,
                      child: Icon(
                        glyph,
                        color: selected ? colors.primary : subdued,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Tooltip(
                      message: title,
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: foreground,
                        ),
                      ),
                    ),
                  ),
                  if (value case final summary?) ...[
                    const SizedBox(width: 10),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: bounds.maxWidth * .38,
                      ),
                      child: Tooltip(
                        message: summary,
                        child: Text(
                          summary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: subdued,
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (trailing case final control?) ...[
                    const SizedBox(width: 10),
                    IconTheme.merge(
                      data: IconThemeData(color: subdued),
                      child: control,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ThemePreview extends StatelessWidget {
  const _ThemePreview({required this.preferences});
  final AppPreferences preferences;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(maxWidth: 350),
      height: 150,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(child: CustomPaint(painter: _PreviewGraph(colors))),
          PositionedDirectional(
            start: 5,
            end: 5,
            bottom: preferences.dock == DockPlacement.floating ? 7 : 0,
            child: Center(
              child: GlassSurface(
                color: colors.surfaceContainerHigh,
                radius: preferences.dock == DockPlacement.floating ? 12 : 0,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.alt_route_rounded,
                        size: 15,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 15),
                      Icon(
                        Icons.description_outlined,
                        size: 15,
                        color: colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 15),
                      Icon(
                        Icons.tune_rounded,
                        size: 15,
                        color: colors.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewGraph extends CustomPainter {
  const _PreviewGraph(this.colors);
  final ColorScheme colors;
  @override
  void paint(Canvas canvas, Size size) {
    final card = Paint()..color = colors.surfaceContainerHighest;
    final accent = Paint()..color = colors.primary;
    final y = size.height * .43;
    final width = size.width;
    for (final x in [.12, .40, .68]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(width * x, y, width * .19, 34),
          const Radius.circular(7),
        ),
        card,
      );
      canvas.drawCircle(Offset(width * x + 10, y + 12), 3, accent);
      if (x != .68) {
        canvas.drawLine(
          Offset(width * (x + .19), y + 17),
          Offset(width * (x + .28), y + 17),
          accent,
        );
      }
    }
    canvas.drawRect(Rect.fromLTWH(0, 0, width, 16), card);
  }

  @override
  bool shouldRepaint(_PreviewGraph oldDelegate) => oldDelegate.colors != colors;
}

class _HexColorDialog extends StatefulWidget {
  const _HexColorDialog({required this.seed, required this.role});
  final Color seed;
  final ThemeColorRole role;

  @override
  State<_HexColorDialog> createState() => _HexColorDialogState();
}

class _HexColorDialogState extends State<_HexColorDialog> {
  late Color? color = widget.seed;
  late final text = TextEditingController(text: colorHex(widget.seed));

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  void select(Color next) {
    text.text = colorHex(next);
    setState(() => color = next);
  }

  @override
  Widget build(BuildContext context) => VroutDialog(
    icon: Icons.palette_outlined,
    title: Text(widget.role.label(context)),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: text,
          decoration: InputDecoration(
            labelText: 'HEX ? #RRGGBB',
            prefixIcon: Icon(Icons.circle, color: color),
          ),
          onChanged: (value) {
            final match = RegExp(
              r'^#?([0-9a-f]{6})$',
              caseSensitive: false,
            ).firstMatch(value.trim());
            setState(
              () => color = match == null
                  ? null
                  : Color(0xFF000000 | int.parse(match[1]!, radix: 16)),
            );
          },
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 5,
          runSpacing: 4,
          children: [
            for (final (label, preset)
                in widget.role == ThemeColorRole.elements
                    ? AccentChoice.values.map(
                        (choice) => (choice.label, choice.color),
                      )
                    : [
                        (uiText(context, 'Чёрный', 'Black'), Colors.black),
                        ('#191919', const Color(0xFF191919)),
                        ('#252525', const Color(0xFF252525)),
                        ('#17202C', const Color(0xFF17202C)),
                        ('#EEEEEE', const Color(0xFFEEEEEE)),
                        (uiText(context, 'Белый', 'White'), Colors.white),
                      ])
              IconButton(
                tooltip: label,
                onPressed: () => select(preset),
                icon: Container(
                  width: 25,
                  height: 25,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: preset,
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outline,
                    ),
                  ),
                  child: preset == color
                      ? Icon(
                          Icons.check_rounded,
                          size: 17,
                          color: contrastingText(preset),
                        )
                      : null,
                ),
              ),
          ],
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, (color: null as Color?)),
        child: Text(uiText(context, 'По умолчанию', 'Default')),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
      ),
      FilledButton(
        onPressed: color == null
            ? null
            : () => Navigator.pop(context, (color: color)),
        child: Text(uiText(context, 'Сохранить', 'Save')),
      ),
    ],
  );
}
