import 'package:material_ui/material_ui.dart';
import 'package:prism_ui/dialog.dart' show AlertMotionRouteMixin;

import 'app_preferences.dart';
import 'glass_surface.dart';
import 'theme.dart';

Future<T?> showVroutDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  return navigator.push(
    _VroutDialogRoute<T>(
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      builder: builder,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor:
          DialogTheme.of(context).barrierColor ??
          Theme.of(context).dialogTheme.barrierColor ??
          Colors.black54,
    ),
  );
}

class _VroutDialogRoute<T> extends PopupRoute<T> with AlertMotionRouteMixin<T> {
  _VroutDialogRoute({
    required this.themes,
    required this.builder,
    required this.barrierLabel,
    required this.barrierColor,
  }) : super(traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop);

  final CapturedThemes themes;
  final WidgetBuilder builder;
  @override
  final String barrierLabel;
  @override
  final Color barrierColor;
  @override
  bool get barrierDismissible => true;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => themes.wrap(
    SafeArea(
      child: Semantics(
        scopesRoute: true,
        explicitChildNodes: true,
        child: Builder(builder: builder),
      ),
    ),
  );
}

class VroutDialog extends StatelessWidget {
  const VroutDialog({
    super.key,
    required this.title,
    this.content,
    this.icon,
    this.description,
    this.actions = const [],
    this.width = 520,
    this.scrollBody = true,
    this.destructive = false,
  });

  final Widget title;
  final Widget? content;
  final IconData? icon;
  final String? description;
  final List<Widget> actions;
  final double width;
  final bool scrollBody, destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surface = colors.surfaceContainer;
    final ink = contrastingText(surface);
    final subdued = Color.alphaBlend(ink.withValues(alpha: .72), surface);
    final accent = destructive ? colors.error : colors.primary;
    final outline = Color.alphaBlend(ink.withValues(alpha: .16), surface);
    final control = Color.alphaBlend(ink.withValues(alpha: .055), surface);
    const controlRadius = BorderRadius.all(Radius.circular(13));
    const shape = RoundedRectangleBorder(borderRadius: controlRadius);
    final inputBorder = OutlineInputBorder(
      borderRadius: controlRadius,
      borderSide: BorderSide(color: outline),
    );
    final modalTheme = theme.copyWith(
      colorScheme: colors.copyWith(
        primary: accent,
        onPrimary: contrastingText(accent),
        onSurface: ink,
        onSurfaceVariant: subdued,
        surfaceContainerHighest: control,
      ),
      textTheme: theme.textTheme.apply(bodyColor: ink, displayColor: ink),
      inputDecorationTheme: theme.inputDecorationTheme.copyWith(
        filled: true,
        fillColor: ink.withValues(alpha: .13),
        hoverColor: Colors.transparent,
        labelStyle: TextStyle(color: subdued),
        hintStyle: TextStyle(color: subdued),
        prefixIconColor: subdued,
        enabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: accent, width: 1.5),
        ),
        errorBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: colors.error),
        ),
        focusedErrorBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: colors.error, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: theme.filledButtonTheme.style?.copyWith(
          shape: const WidgetStatePropertyAll(shape),
          minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: ink,
          shape: shape,
          minimumSize: const Size(0, 44),
        ),
      ),
    );

    return Dialog(
      elevation: 0,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(24)),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      constraints: BoxConstraints(maxWidth: width),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final gutter = bounds.maxWidth < 380 ? 16.0 : 24.0;
          final header = Padding(
            padding: EdgeInsetsDirectional.fromSTEB(gutter, 20, gutter - 5, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (icon case final glyph?)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 12),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: .17),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(glyph, color: accent, size: 21),
                    ),
                  ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          namesRoute: true,
                          child: DefaultTextStyle(
                            style: modalTheme.textTheme.titleLarge!.copyWith(
                              fontWeight: FontWeight.w800,
                              height: 1.17,
                            ),
                            child: title,
                          ),
                        ),
                        if (description case final text?) ...[
                          const SizedBox(height: 6),
                          Text(
                            text,
                            style: modalTheme.textTheme.bodySmall?.copyWith(
                              color: subdued,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: uiText(context, 'Закрыть окно', 'Close dialog'),
                  onPressed: () => Navigator.maybePop(context),
                  icon: Icon(Icons.close_rounded, color: subdued, size: 20),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          );
          final body = content == null
              ? null
              : Padding(
                  padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 16),
                  child: content,
                );
          final footer = actions.isEmpty
              ? null
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Divider(height: 1, color: outline),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: gutter,
                        vertical: 12,
                      ),
                      child: OverflowBar(
                        alignment: MainAxisAlignment.end,
                        overflowAlignment: OverflowBarAlignment.end,
                        spacing: 8,
                        overflowSpacing: 6,
                        children: actions,
                      ),
                    ),
                  ],
                );
          final compact = bounds.maxHeight < 300;
          final scrollHeader =
              bounds.maxWidth < 380 &&
              MediaQuery.textScalerOf(context).scale(16) > 24;
          Widget scroll(Widget child) =>
              SingleChildScrollView(primary: false, child: child);
          final layout = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!compact && scrollHeader)
                Flexible(
                  child: scroll(
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [header, ?body],
                    ),
                  ),
                )
              else ...[
                header,
                if (body != null)
                  if (compact)
                    body
                  else
                    Flexible(child: scrollBody ? scroll(body) : body),
              ],
              ?footer,
            ],
          );

          return SizedBox(
            width: width,
            child: LiquidGlassLens(
              child: Theme(
                data: modalTheme,
                child: Material(
                  type: MaterialType.transparency,
                  child: compact ? scroll(layout) : layout,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
