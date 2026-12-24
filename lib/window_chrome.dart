import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'app_preferences.dart';
import 'theme.dart';

class WindowChrome extends StatefulWidget {
  const WindowChrome({super.key, required this.running, required this.busy});

  final bool running, busy;

  @override
  State<WindowChrome> createState() => _WindowChromeState();
}

class _WindowChromeState extends State<WindowChrome>
    with WidgetsBindingObserver {
  static const channel = MethodChannel('vrout/window');
  bool maximized = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) refresh();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeMetrics() => refresh();

  Future<void> refresh() async {
    if (!Platform.isWindows) return;
    try {
      final value = await channel.invokeMethod<bool>('isMaximized');
      if (mounted && value != null && value != maximized) {
        setState(() => maximized = value);
      }
    } on MissingPluginException {
      // Widget tests have no native caption.
    }
  }

  void action(String method) => channel.invokeMethod<void>(method);

  Widget control(
    String label,
    IconData icon,
    String method, {
    bool close = false,
  }) => Tooltip(
    message: label,
    child: SizedBox(
      width: 40,
      height: 36,
      child: IconButton(
        onPressed: () => action(method),
        icon: Icon(icon, size: 16),
        style: IconButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.onSurface,
          hoverColor: close
              ? Palette.redWash
              : Theme.of(context).colorScheme.surfaceContainerHighest,
          shape: const RoundedRectangleBorder(),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final status = widget.busy
        ? uiText(context, 'Выполняется…', 'Working…')
        : widget.running
        ? uiText(context, 'Запущено', 'Running')
        : uiText(context, 'Остановлено', 'Stopped');
    final controlsWidth = Platform.isWindows ? 120.0 : 0.0;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
        ),
        child: LayoutBuilder(
          builder: (context, bounds) {
            final statusWidth = math.max(
              0.0,
              bounds.maxWidth - controlsWidth * 2 - 12,
            );
            return SizedBox(
              width: bounds.maxWidth,
              height: 37,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    right: controlsWidth,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanStart: Platform.isWindows
                          ? (_) => action('move')
                          : null,
                      onDoubleTap: Platform.isWindows
                          ? () => action('maximize')
                          : null,
                      child: const Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: EdgeInsets.only(left: 14),
                          child: Text(
                            'VROUT',
                            style: TextStyle(
                              fontSize: 12,
                              letterSpacing: 1.0,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  IgnorePointer(
                    child: Semantics(
                      liveRegion: true,
                      label: status,
                      excludeSemantics: true,
                      child: SizedBox(
                        width: statusWidth,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            status,
                            maxLines: 1,
                            style: caption.copyWith(
                              color: widget.running
                                  ? Palette.green
                                  : Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (Platform.isWindows)
                    Positioned(
                      right: 0,
                      top: 0,
                      child: Row(
                        children: [
                          control(
                            'Свернуть окно',
                            Icons.remove_rounded,
                            'minimize',
                          ),
                          control(
                            maximized ? 'Восстановить окно' : 'Развернуть окно',
                            maximized
                                ? Icons.filter_none_rounded
                                : Icons.crop_square_rounded,
                            'maximize',
                          ),
                          control(
                            'Закрыть окно',
                            Icons.close_rounded,
                            'close',
                            close: true,
                          ),
                        ],
                      ),
                    ),
                  if (Platform.isWindows && !maximized)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: 5,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.resizeUpDown,
                        child: Listener(
                          behavior: HitTestBehavior.opaque,
                          onPointerDown: (event) {
                            if (event.buttons == kPrimaryMouseButton) {
                              action('resizeTop');
                            }
                          },
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
