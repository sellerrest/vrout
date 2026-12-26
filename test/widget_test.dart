import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/liquid_glass.dart' as prism;
import 'package:vrout/app_preferences.dart';
import 'package:vrout/configurations.dart';
import 'package:vrout/core_options.dart';
import 'package:vrout/editor.dart';
import 'package:vrout/geobases.dart';

import 'package:vrout/graph.dart';
import 'package:vrout/glass_surface.dart';
import 'package:vrout/glass_select.dart';
import 'package:vrout/main.dart';
import 'package:vrout/outputs.dart';
import 'package:vrout/pages.dart';
import 'package:vrout/routing.dart';
import 'package:vrout/stats_page.dart';
import 'package:vrout/subscription_metadata.dart';
import 'package:vrout/theme.dart';
import 'package:vrout/theme_settings.dart';
import 'package:vrout/vrout_dialog.dart';
import 'package:vrout/windows_network.dart';
import 'package:vrout/windows_apps.dart';
import 'package:vrout/window_chrome.dart';

void main() {
  testWidgets('keeps graph zoom and pan after returning from statistics', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(Vrout(initial: Routing.initial()));
    await tester.pumpAndSettle();

    final reset = find.byTooltip('Показать всю схему');
    final rule = find.text('Весь трафик');
    final fittedPosition = tester.getCenter(rule);
    await tester.tap(find.byTooltip('Уменьшить масштаб'));
    await tester.pumpAndSettle();
    final graph = tester.getRect(find.byType(RouteGraph));
    await tester.dragFrom(
      graph.topLeft + const Offset(16, 20),
      const Offset(45, 37),
    );
    await tester.pumpAndSettle();
    final position = tester.getCenter(rule);
    final zoom = tester
        .widget<Text>(find.descendant(of: reset, matching: find.byType(Text)))
        .data;
    expect(position, isNot(fittedPosition));

    await tester.tap(find.text('Статистика'));
    await tester.pumpAndSettle();
    expect(find.byType(RouteGraph), findsNothing);
    await tester.tap(find.text('Панель'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(rule), position);
    expect(find.text(zoom!), findsOneWidget);

    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(tester.getCenter(rule), fittedPosition);
  });

  testWidgets(
    'uses a dark theme and applies glass settings in a translated workspace',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1240, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        Vrout(
          initial: Routing.initial(),
          preferences: const AppPreferences(language: AppLanguage.japanese),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('ツール'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('テーマ'));
      await tester.pumpAndSettle();
      expect(find.text('テーマモード'), findsNothing);
      final theme = Theme.of(tester.element(find.text('色')));
      expect(theme.brightness, Brightness.dark);
      expect(theme.scaffoldBackgroundColor, Colors.black);
      final glass = find.text('最大');
      await tester.ensureVisible(glass);
      await tester.pumpAndSettle();
      await tester.tap(glass);
      await tester.pumpAndSettle();
      expect(
        GlassAppearance.of(tester.element(glass)).level,
        GlassLevel.maximum.index,
      );
      expect(find.byType(BackdropFilter), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'switches language and opens the core settings from the proxy port',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1240, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(Vrout(initial: Routing.initial()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Порт прокси'));
      await tester.pumpAndSettle();
      expect(find.text('Порт системного прокси'), findsOneWidget);
      expect(find.text('Тайм-аут пинга'), findsNothing);
      await tester.tap(find.text('Перехват DNS'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Резолвить через прокси'));
      await tester.pumpAndSettle();
      expect(find.text('Фильтр Fake-IP'), findsNothing);
      await tester.tap(find.byTooltip('Назад'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Назад'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Язык'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();
      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.text('Language'), findsOneWidget);
      await tester.tap(find.text('Dashboard'));
      await tester.pumpAndSettle();
      expect(find.text('System proxy'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('Keyboard shortcuts'), findsOneWidget);
    },
  );

  testWidgets(
    'applies a quick preset and keeps dark backgrounds with custom appearance',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1240, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final routing = Routing.initial().copyWith(
        rulePresets: const [
          RulePreset('fixture', 'Test rule', ['192.0.2.1'], [], []),
        ],
        profiles: const [
          Subscription('provider', 'Provider', '', '', [
            VpnNode('Test server', 'VLESS'),
          ], metadata: SubscriptionMetadata(usedBytes: 25, totalBytes: 100)),
        ],
      );
      await tester.pumpWidget(Vrout(initial: routing));
      await tester.tap(find.byTooltip('Быстрый пресет'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Сервер VPN'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Provider · Test server').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Применить пресет'));
      await tester.pumpAndSettle();
      final graph = tester.widget<RouteGraph>(find.byType(RouteGraph));
      expect(graph.routing.tun, isTrue);
      expect(graph.routing.fallback.node, 'Test server');
      expect(graph.routing.dns.target.key, graph.routing.fallback.key);
      await tester.tap(find.text('Инструменты'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Тема'));
      await tester.pumpAndSettle();
      final swatch = find.byTooltip('Аметист');
      await tester.ensureVisible(swatch);
      await tester.tap(swatch);
      await tester.pumpAndSettle();
      final theme = Theme.of(tester.element(find.text('Цвета')));
      expect(theme.colorScheme.primary, AccentChoice.amethyst.color);
      expect(theme.scaffoldBackgroundColor, Colors.black);
      expect(theme.colorScheme.surfaceContainer, const Color(0xFF191919));
      final grid = find.text('Клеточки');
      await tester.ensureVisible(grid);
      await tester.tap(grid);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Панель'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<RouteGraph>(find.byType(RouteGraph)).canvasPattern,
        CanvasPattern.grid,
      );
      final paint =
          tester
                  .widget<CustomPaint>(
                    find.byWidgetPredicate(
                      (widget) =>
                          widget is CustomPaint && widget.painter is GraphPaint,
                    ),
                  )
                  .painter!
              as GraphPaint;
      expect(
        paint.lineColor,
        Color.lerp(Colors.black, theme.colorScheme.primary, .84),
      );
      await tester.tap(find.text('Статистика'));
      await tester.pumpAndSettle();
      expect(
        tester.widgetList<TrafficCard>(find.byType(TrafficCard)).last.color,
        theme.colorScheme.primary,
      );
      expect(
        tester.widgetList<MemoryLabel>(find.byType(MemoryLabel)).first.color,
        theme.colorScheme.primary,
      );
      await tester.tap(find.text('Профили'));
      await tester.pumpAndSettle();
      final traffic = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(traffic.color, theme.colorScheme.primary);
      expect(traffic.backgroundColor, theme.colorScheme.primaryContainer);
      await tester.tap(find.text('Свои правила'));
      await tester.pumpAndSettle();
      final tile = tester.widget<Container>(
        find
            .descendant(
              of: find.byType(IconTile),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(
        (tile.decoration! as BoxDecoration).color,
        theme.colorScheme.primaryContainer,
      );
      await tester.tap(find.text('Инструменты'));
      await tester.pumpAndSettle();
      for (final row in find.byType(SettingsRow).evaluate()) {
        expect(
          (row.renderObject! as RenderBox).size.height,
          SettingsRow.height,
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  test('recovers metadata from old profiles and persists provider values', () {
    final old = {
      'id': 'old',
      'name': Subscription.defaultName,
      'url': 'https://vpn.example/sub',
      'payload':
          '#profile-title: Провайдер\n'
          '#announce: Сообщение\n'
          '#subscription-userinfo: upload=-1; download=256; total=0; expire=0',
      'nodes': [],
    };
    final profile = Subscription.fromJson(old);
    final restored = Subscription.fromJson(
      jsonDecode(jsonEncode(profile)) as Map<String, dynamic>,
    );
    expect(restored.displayName, 'Провайдер');
    expect(restored.metadata.description, 'Сообщение');
    expect(restored.metadata.usedBytes, 256);
    expect(restored.metadata.totalBytes, 0);
    expect(restored.metadata.expiresAt, isNull);
    expect(
      Subscription.fromJson({...old, 'name': 'Мой VPN'}).displayName,
      'Мой VPN',
    );
  });

  testWidgets('subscription cards show provider data and wrap across columns', (
    tester,
  ) async {
    final metadata = SubscriptionMetadata.parse(
      '#profile-title: Провайдер VPN\n#announce: Поддержка в чате\n'
      '#subscription-userinfo: upload=536870912; download=536870912; '
      'total=2147483648; expire=${DateTime(2030, 4, 17, 12).millisecondsSinceEpoch ~/ 1000}',
    );
    final profiles = [
      Subscription('one', '', '', '', const [], metadata: metadata),
      const Subscription('two', 'Вторая', '', '', []),
      const Subscription('three', 'Третья', '', '', []),
    ];
    String? refreshed;
    Future<void> render(double width, {bool largeRtl = false}) async {
      await tester.binding.setSurfaceSize(Size(width, 1200));
      await tester.pumpWidget(
        MaterialApp(
          theme: vroutTheme(),
          home: Directionality(
            textDirection: largeRtl ? TextDirection.rtl : TextDirection.ltr,
            child: MediaQuery(
              data: MediaQueryData(
                textScaler: TextScaler.linear(largeRtl ? 2 : 1),
              ),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: ProfilesPage(
                    profiles: profiles,
                    importing: false,
                    onAdd: () {},
                    onUpdate: (profile) => refreshed = profile.id,
                    onEdit: (_) {},
                    onRemove: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    addTearDown(() => tester.binding.setSurfaceSize(null));
    double top(String id) => tester.getTopLeft(find.byKey(ValueKey(id))).dy;
    await render(960);
    expect(top('one'), top('three'));
    expect(find.text('Провайдер VPN'), findsOneWidget);
    expect(find.text('Поддержка в чате'), findsOneWidget);
    expect(find.text('1 ГБ / 2 ГБ'), findsOneWidget);
    expect(find.text('Дата истечения: 17.04.2030'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator).first,
          )
          .value,
      0.5,
    );
    await tester.tap(find.byTooltip('Действия с подпиской').at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Обновить'));
    expect(refreshed, 'two');
    await tester.pumpAndSettle();
    await render(670);
    expect(top('one'), top('two'));
    expect(top('three'), greaterThan(top('two')));
    await render(320, largeRtl: true);
    expect(top('two'), greaterThan(top('one')));
    expect(top('three'), greaterThan(top('two')));
  });

  test('centers each graph column with a long list of rules', () {
    final routing = Routing(
      rules: [
        for (var row = 0; row < 7; row++)
          RouteRule(
            'row-$row',
            'Rule $row',
            RuleKind.suffix,
            'test',
            RouteTarget.direct,
          ),
      ],
    );
    final positions = scenePositions(routing);
    final inputCenter =
        (positions['input-tun']!.y + positions['input-system']!.y + 132) / 2;
    final ruleCenter =
        (positions[dnsRuleId]!.y + positions[fallbackId]!.y + 64) / 2;
    final outputCenter =
        (positions[RouteTarget.direct.key]!.y +
            positions[RouteTarget.block.key]!.y +
            64) /
        2;
    expect([inputCenter, ruleCenter, outputCenter], [0, 0, 0]);
  });

  testWidgets('rejects the built-in port in the custom inbound form', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(Vrout(initial: Routing.initial()));
    await tester.tap(find.byTooltip('Добавить вход'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.first, 'Мой прокси');
    await tester.enterText(fields.at(2), '7890');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(find.text('Порт 7890 уже назначен другому входу.'), findsOneWidget);
    expect(
      tester.widget<RouteGraph>(find.byType(RouteGraph)).routing.inbounds,
      isEmpty,
    );
  });

  testWidgets('reorders graph rules from the hover grip', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      Vrout(
        initial: Routing(
          rules: const [
            RouteRule(
              'first',
              'Alpha',
              RuleKind.suffix,
              'a.example',
              RouteTarget.direct,
            ),
            RouteRule(
              'second',
              'Beta',
              RuleKind.suffix,
              'b.example',
              RouteTarget.direct,
            ),
            RouteRule(
              'third',
              'Gamma',
              RuleKind.suffix,
              'c.example',
              RouteTarget.block,
            ),
          ],
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(find.text('Alpha')));
    await tester.pump();
    final grip = find.byKey(const ValueKey('priority-grip-first'));
    final start = tester.getCenter(grip);
    final visibility = find.ancestor(of: grip, matching: find.byType(Opacity));
    expect(tester.widget<Opacity>(visibility.first).opacity, 1);
    await mouse.moveTo(start);
    await mouse.down(start);
    final targetY = tester.getCenter(find.text('Gamma')).dy;
    await mouse.moveTo(Offset(start.dx, targetY));
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();
    final routing = tester.widget<RouteGraph>(find.byType(RouteGraph)).routing;
    expect(routing.rules.map((rule) => rule.id), ['second', 'third', 'first']);
  });

  test('migrates a legacy scheme and persists independent configurations', () {
    final old = Routing.initial().copyWith(
      tun: true,
      port: 18800,
      fallback: RouteTarget.block,
      corePath: 'custom/mihomo.exe',
      rulePresets: [const RulePreset('shared', 'Shared', [], [], [])],
    );
    Map<String, dynamic> encoded(Object value) =>
        jsonDecode(jsonEncode(value)) as Map<String, dynamic>;
    var configs = RoutingConfigurations.fromJson(
      encoded(old)
        ..['manualPositions'] = {
          'input-tun': [10000, 20000],
        },
    );
    final original = configs.selectedId;
    configs = configs.add('Рабочая');
    final work = configs.selectedId;
    expect(configs.selected.routing.fallback.key, RouteTarget.direct.key);
    expect(configs.selected.routing.tun, isFalse);
    expect(configs.selected.routing.port, 18800);
    expect(configs.selected.routing.rulePresets.single.id, 'shared');
    configs = configs.update(configs.selected.routing.copyWith(port: 18801));
    configs = configs.select(original).add('Копия', copyOf: original);
    configs = configs.rename('Поездки');
    final read = RoutingConfigurations.fromJson(encoded(configs));
    expect(read.selected.name, 'Поездки');
    expect(read.selected.routing.tun, isTrue);
    expect(read.selected.routing.toJson(), isNot(contains('manualPositions')));
    expect(read.selected.routing.corePath, 'custom/mihomo.exe');
    expect(read.select(work).selected.routing.port, 18801);
    expect(read.remove(read.selectedId).selectedId, original);
  });

  testWidgets('creates and switches configurations from the top toolbar', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      Vrout(initial: Routing.initial().copyWith(tun: true)),
    );
    final menu = find.byKey(const ValueKey('configuration-menu'));
    final graph = find.byType(RouteGraph);
    final trigger = find.ancestor(
      of: menu,
      matching: find.byType(LiquidGlassLens),
    );
    expect(
      tester.widget<LiquidGlassLens>(trigger).solidColor,
      Theme.of(tester.element(menu)).colorScheme.surfaceContainer,
    );
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(tester.widget<LiquidGlassLens>(trigger).solidColor, isNull);
    await tester.tap(find.text('Новая конфигурация'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Поездки');
    await tester.tap(find.text('Создать'));
    await tester.pumpAndSettle();
    expect(find.text('Поездки'), findsOneWidget);
    expect(tester.widget<RouteGraph>(graph).routing.tun, isFalse);

    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Основная'));
    await tester.pumpAndSettle();
    expect(tester.widget<RouteGraph>(graph).routing.tun, isTrue);
  });

  testWidgets('manages a configuration directly from its row', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final initial = Routing.initial().copyWith(tun: true);
    final configurations = RoutingConfigurations.initial(initial)
        .add('Поездки')
        .select('default');
    await tester.pumpWidget(
      Vrout(initial: initial, configurations: configurations),
    );
    final menu = find.byKey(const ValueKey('configuration-menu'));
    Future<void> openActions(String name) async {
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(find.text('Новая конфигурация'), findsOneWidget);
      expect(find.byType(LiquidGlassLens), findsNWidgets(2));
      expect(find.text('Переименовать'), findsNothing);
      await tester.tap(find.byTooltip('Действия · $name'));
      await tester.pumpAndSettle();
      expect(find.byType(LiquidGlassLens), findsNWidgets(3));
    }

    await openActions('Поездки');
    expect(find.text('Создать копию'), findsOneWidget);
    expect(find.text('Удалить'), findsOneWidget);
    await tester.tap(find.text('Переименовать'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Путешествия');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(find.text('Основная'), findsOneWidget);

    await openActions('Путешествия');
    await tester.tap(find.text('Создать копию'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Копия поездки');
    await tester.tap(find.text('Создать'));
    await tester.pumpAndSettle();
    expect(find.text('Основная'), findsOneWidget);
    expect(
      tester.widget<RouteGraph>(find.byType(RouteGraph)).routing.tun,
      isTrue,
    );

    await openActions('Путешествия');
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    expect(find.text('«Путешествия» будет удалена.'), findsOneWidget);
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(find.text('Путешествия'), findsNothing);
    await tester.tap(find.text('Копия поездки'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<RouteGraph>(find.byType(RouteGraph)).routing.tun,
      isFalse,
    );
  });

  testWidgets('keeps toolbar actions reachable in a narrow mirrored window', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final layout = RoutingConfigurations.initial(Routing.initial())
        .rename('Конфигурация с длинным названием для поездок и дома');
    await tester.pumpWidget(
      MaterialApp(
        theme: vroutTheme(),
        locale: const Locale('ru'),
        supportedLocales: const [Locale('ru')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Workspace(
              initial: layout.selected.routing,
              configurations: layout,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final menu = find.byKey(const ValueKey('configuration-menu'));
    expect(menu.hitTestable(), findsOneWidget);
    final connect = find.byTooltip('Подключить');
    expect(connect.hitTestable(), findsOneWidget);
    final connectIcon = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == 'Подключить',
    );
    expect(
      tester
          .widget<IconButton>(connectIcon)
          .style
          ?.backgroundColor
          ?.resolve({}),
      Palette.red,
    );
    expect(find.byTooltip('Добавить выход').hitTestable(), findsOneWidget);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(find.text('Новая конфигурация').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'adds a process rule directly when the app is absent from the scan',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(Vrout(initial: Routing.initial()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Добавить правило'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('По имени процесса'));
      await tester.pumpAndSettle();
      final input = find.byType(TextFormField);
      await tester.enterText(input, r'D:\Portable\AnyDesk.exe');
      await tester.tap(find.text('Добавить'));
      await tester.pumpAndSettle();
      expect(
        find.text('Укажите имя файла с расширением .exe.'),
        findsOneWidget,
      );
      await tester.enterText(input, 'AnyDesk.exe');
      await tester.tap(find.text('Добавить'));
      await tester.pumpAndSettle();
      final graph = tester.widget<RouteGraph>(find.byType(RouteGraph));
      final rule = graph.routing.rules.single;
      expect(rule.kind, RuleKind.process);
      expect(rule.value, 'AnyDesk.exe');
      expect(rule.enabled, isFalse);
      expect(find.byType(VroutDialog), findsNothing);
    },
  );

  testWidgets('finds installed apps, geodata categories and custom rules', (
    tester,
  ) async {
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4n2L0HwAGkAKVjgB0EgAAAABJRU5ErkJggg==',
    );
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RulePicker(
            presets: const [
              RulePreset('work', 'Работа', [], ['example.com'], []),
            ],
            geobases: _FixtureGeobases(),
            scanApps: () async => [
              WindowsApp('Minecraft', 'Minecraft.exe', icon: png),
            ],
            onRules: () {},
            onGeobases: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Minecraft.exe'), findsOneWidget);
    final icon = tester.widget<Image>(find.byType(Image));
    expect((icon.image as MemoryImage).bytes, png);
    expect(find.text('RU'), findsNothing);
    await tester.tap(find.text('Геобазы'));
    await tester.pumpAndSettle();
    expect(find.text('RU'), findsOneWidget);
    await tester.tap(find.text('MetaCubeX GeoSite'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MetaCubeX GeoIP'));
    await tester.pumpAndSettle();
    expect(find.text('US'), findsOneWidget);
    expect(find.text('Minecraft'), findsNothing);
    await tester.tap(find.text('Свои'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'example.com');
    await tester.pumpAndSettle();
    expect(find.text('Работа'), findsOneWidget);
    expect(find.text('US'), findsNothing);

    final rule = RouteRule(
      'minecraft',
      'Minecraft',
      RuleKind.process,
      'Minecraft.exe',
      RouteTarget.direct,
      icon: png,
    ).withTarget(RouteTarget.block, enabled: true);
    await tester.pumpWidget(
      Vrout(
        initial: Routing.initial().copyWith(
          rules: [RouteRule.fromJson(rule.toJson())],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final blockIcon = tester.widget<Image>(
      find.descendant(
        of: find.byType(RouteGraph),
        matching: find.byType(Image),
      ),
    );
    expect((blockIcon.image as MemoryImage).bytes, png);
  });

  testWidgets('the sidebar edge toggles the menu and tabs cross-fade', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(Vrout(initial: Routing.initial()));
    final sidebar = find.byType(Sidebar);
    final edge = find.byKey(const ValueKey('sidebar-edge'));
    expect(
      find.descendant(of: sidebar, matching: find.text('vrout')),
      findsNothing,
    );
    expect(
      tester.widget<InkWell>(edge).mouseCursor,
      SystemMouseCursors.resizeLeftRight,
    );
    expect(tester.getSize(sidebar).width, 213);
    await tester.tap(edge);
    await tester.pumpAndSettle();
    expect(tester.getSize(sidebar).width, 62);
    await tester.tap(edge);
    await tester.pumpAndSettle();
    expect(tester.getSize(sidebar).width, 213);

    final graph = find.byType(RouteGraph);
    final frame = find.ancestor(
      of: graph,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).color == Colors.black,
      ),
    );
    expect(frame, findsOneWidget);
    await tester.tap(find.text('Свои правила'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(graph, findsOneWidget);
    expect(find.byType(RulesPage), findsOneWidget);
    await tester.pumpAndSettle();
    expect(graph, findsNothing);
  });

  testWidgets('custom caption spans the window and sends control commands', (
    tester,
  ) async {
    const channel = MethodChannel('vrout/window');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final commands = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'isMaximized') return true;
      commands.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(Vrout(initial: Routing.initial()));
    await tester.pumpAndSettle();
    final title = find.descendant(
      of: find.byType(WindowChrome),
      matching: find.text('VROUT'),
    );
    expect(tester.getTopLeft(title).dx, 14);
    expect(tester.getCenter(find.byTooltip('Закрыть окно')).dx, 1420);
    for (final label in [
      'Свернуть окно',
      'Восстановить окно',
      'Закрыть окно',
    ]) {
      await tester.tap(find.byTooltip(label));
      await tester.pump();
    }
    expect(commands, ['minimize', 'maximize', 'close']);
  }, skip: !Platform.isWindows);

  testWidgets(
    'subscription form sends the selected User-Agent and HWID setting',
    (tester) async {
      SubscriptionDetails? details;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  details = await showDialog<SubscriptionDetails>(
                    context: context,
                    builder: (_) => const SubscriptionDialog(),
                  );
                },
                child: const Text('Открыть'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Открыть'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      final hwidSwitch = find.byType(SwitchListTile);
      expect(
        tester.widget<TextFormField>(fields.at(2)).controller?.text,
        'vrout',
      );
      expect(tester.widget<SwitchListTile>(hwidSwitch).value, isFalse);
      await tester.enterText(fields.first, 'https://example.org/config');
      await tester.enterText(fields.at(2), 'Fixture/1.0');
      await tester.ensureVisible(hwidSwitch);
      await tester.tap(hwidSwitch);
      await tester.tap(find.text('Импортировать'));
      await tester.pumpAndSettle();
      expect(details?.userAgent, 'Fixture/1.0');
      expect(details?.sendHwid, isTrue);
    },
  );

  testWidgets('layouts the inputs and shows the effective DNS path', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1920, 1080));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(Vrout(initial: Routing.initial()));
    final graph = find.byType(RouteGraph);
    expect(
      tester.getRect(graph).left,
      tester.getRect(find.byType(Sidebar)).right + 15,
    );
    expect(tester.getRect(graph).right, 1905);
    expect(tester.getSize(graph).height, greaterThan(880));
    for (final name in [
      'Клиент TUN',
      'Перехват DNS',
      'Системный прокси',
      'Порт прокси',
      'Весь трафик',
      'DNS-запросы',
      'TUN отключен',
      'Прямой выход',
      'Блок выход',
    ]) {
      expect(find.text(name), findsOneWidget);
    }
    for (final removed in [
      'Локальная сеть',
      'Локальные IPv4 и IPv6',
      'Источник',
      'Назначения',
      'Конструктор маршрутов',
      'Серверы из подписок',
    ]) {
      expect(find.text(removed), findsNothing);
    }
    GraphPaint readPainter() =>
        tester
                .widget<CustomPaint>(
                  find.byWidgetPredicate(
                    (widget) =>
                        widget is CustomPaint && widget.painter is GraphPaint,
                  ),
                )
                .painter
            as GraphPaint;
    final painter = readPainter();
    expect(painter.edges, hasLength(6));
    expect(
      painter.edges.where((edge) => edge.end == painter.junction),
      hasLength(2),
    );
    final proxyArrow = painter.edges
        .where((edge) => edge.end == painter.junction)
        .last;
    expect(proxyArrow.enabled, isTrue);
    expect(painter.edges.where((edge) => edge.axis == Axis.vertical), isEmpty);
    expect(
      painter.edges.where((edge) => edge.arrow).length,
      painter.edges.where((edge) => edge.end != painter.junction).length,
    );
    final tunRect = tester.getRect(find.byKey(const ValueKey('input-tun')));
    final tunPort = tunRect.centerRight - tester.getTopLeft(graph);
    final disabled = painter.edges.where(
      (edge) => (edge.start - tunPort).distance < .01,
    );
    expect(disabled, hasLength(2));
    expect(
      disabled.every((edge) => !edge.enabled && edge.color == Palette.red),
      isTrue,
    );
    GraphNode card(String title) => tester.widget<GraphNode>(
      find.byWidgetPredicate(
        (widget) => widget is GraphNode && widget.title == title,
      ),
    );
    expect(card('Клиент TUN').color, Palette.red);
    expect(card('Системный прокси').color, Palette.red);
    expect(card('DNS-запросы').color, Palette.red);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('input-system')),
        matching: find.text('Порт прокси'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Системный прокси'));
    await tester.tap(find.text('Клиент TUN'));
    await tester.pumpAndSettle();
    expect(find.text('TUN отключен'), findsNothing);
    expect(readPainter().edges, hasLength(6));
    final enabled = readPainter().edges.where(
      (edge) => (edge.start - tunPort).distance < .01,
    );
    expect(enabled, hasLength(2));
    expect(enabled.every((edge) => edge.enabled), isTrue);
    expect(card('Клиент TUN').color, Palette.green);
    expect(card('Системный прокси').color, Palette.green);
    expect(card('DNS-запросы').color, Palette.green);
    expect(
      readPainter().edges.where((edge) => edge.axis == Axis.vertical),
      isEmpty,
    );
  });

  testWidgets('creates a named rule and connects its graph block', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(Vrout(initial: Routing.initial()));
    await tester.tap(find.text('Свои правила'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Создать правило'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Discord');
    await tester.enterText(fields.at(1), '192.0.2.7\n2001:db8::/32');
    await tester.enterText(fields.at(2), 'discord.com, *.discord.com, discord');
    await tester.enterText(fields.at(3), 'Discord.exe, Minecraft.exe');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(find.text('Discord'), findsOneWidget);

    await tester.tap(find.text('Панель'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Добавить правило'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'minecraft.exe');
    await tester.pumpAndSettle();
    expect(find.text('Discord'), findsNothing);
    await tester.tap(find.text('Свои'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discord'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discord'));
    await tester.pump();
    await tester.tap(find.text('Блок выход'));
    await tester.pumpAndSettle();
    final routing = tester.widget<RouteGraph>(find.byType(RouteGraph)).routing;
    expect(routing.rules.single.kind, RuleKind.preset);
    expect(routing.rules.single.value, routing.rulePresets.single.id);
    expect(routing.rules.single.target.kind, RouteTarget.block.kind);
    expect(routing.rules.single.enabled, isTrue);
  });

  testWidgets('adds a flagged exit, links the rule and pans with a left drag', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final routing = Routing.initial().copyWith(
      rules: const [
        RouteRule(
          'github',
          'GitHub',
          RuleKind.suffix,
          'github.com',
          RouteTarget.unassigned,
          enabled: false,
        ),
      ],
      profiles: const [
        Subscription('test', 'Fixture', 'https://example.org', '', [
          VpnNode('🇫🇮 Финляндия', 'VLESS'),
          VpnNode('Германия 🇩🇪', 'VLESS'),
        ]),
      ],
    );
    await tester.pumpWidget(Vrout(initial: routing));
    final graph = find.byType(RouteGraph);
    await tester.tap(find.byTooltip('Добавить выход'));
    await tester.pumpAndSettle();
    expect(find.text('🇫🇮 Финляндия'), findsNothing);
    expect(find.text('🇫🇮'), findsOneWidget);
    expect(find.byTooltip('Измерить задержку Финляндия'), findsOneWidget);
    await tester.tap(find.text('Финляндия'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<RouteGraph>(graph).routing.placed.single.node,
      '🇫🇮 Финляндия',
    );

    await tester.tap(find.text('GitHub'));
    await tester.pump();
    final output = find.text('Финляндия');
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(graph));
    final paint = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is GraphPaint,
    );
    final firstTip = (tester.widget<CustomPaint>(paint).painter as GraphPaint)
        .edges
        .singleWhere((edge) => edge.live)
        .end;
    await mouse.moveTo(tester.getCenter(output));
    await tester.pump();
    expect(
      (tester.widget<CustomPaint>(paint).painter as GraphPaint).edges
          .singleWhere((edge) => edge.live)
          .end,
      isNot(firstTip),
    );
    await mouse.removePointer();
    await tester.tap(output);
    await tester.pumpAndSettle();
    expect(
      tester.widget<RouteGraph>(graph).routing.rules.single.target.node,
      '🇫🇮 Финляндия',
    );

    final block = find.text('Блок выход');
    final blank = tester.getTopLeft(graph) + const Offset(28, 55);
    final before = tester.getCenter(block);
    final pan = await tester.startGesture(blank, kind: PointerDeviceKind.mouse);
    await pan.moveBy(const Offset(0, 25));
    await tester.pump();
    await pan.moveBy(const Offset(-65, 40));
    await pan.up();
    await tester.pump();
    expect(
      (tester.getCenter(block) - before - const Offset(-65, 65)).distance,
      lessThan(.01),
    );

    final position = tester.getCenter(block);
    await tester.drag(
      block,
      const Offset(-70, 34),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(tester.getCenter(block), position);

    final oldScale = tester
        .widget<Text>(
          find.byWidgetPredicate(
            (widget) =>
                widget is Text && RegExp(r'^\d+%$').hasMatch(widget.data ?? ''),
          ),
        )
        .data;
    await tester.sendEventToBinding(
      PointerScrollEvent(
        kind: PointerDeviceKind.mouse,
        position: tester.getCenter(graph),
        scrollDelta: const Offset(0, -150),
      ),
    );
    await tester.pump();
    expect(find.text(oldScale!), findsNothing);
  });

  testWidgets('edits the built-in DNS block and links it to an output', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      Vrout(
        initial: Routing(
          rules: [],
          dns: const DnsSettings(mode: DnsMode.proxy),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Добавить правило'));
    await tester.pumpAndSettle();
    expect(find.textContaining('уже на схеме'), findsNothing);
    await tester.tap(find.text('Закрыть'));
    await tester.pumpAndSettle();
    final graph = find.byType(RouteGraph);
    await tester.tap(find.byTooltip('Настройки DNS'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    expect(
      tester.widget<TextFormField>(fields.first).controller!.text,
      DnsSettings.defaultPrimary.join('\n'),
    );
    expect(
      tester.widget<TextFormField>(fields.last).controller!.text,
      DnsSettings.defaultFallback.join('\n'),
    );
    await tester.enterText(fields.last, '9.9.9.9\n149.112.112.112');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DNS-запросы'));
    await tester.pump();
    await tester.tap(find.text('Блок выход'));
    await tester.pumpAndSettle();
    Routing current() => tester.widget<RouteGraph>(graph).routing;
    final state = current();
    expect(state.dns.fallback, ['9.9.9.9', '149.112.112.112']);
    expect(state.dns.target.key, RouteTarget.block.key);
    expect(state.effectiveDnsTarget.key, RouteTarget.direct.key);
    await tester.tap(find.text('Клиент TUN'));
    await tester.pumpAndSettle();
    expect(current().effectiveDnsTarget.key, RouteTarget.block.key);
    await tester.tap(find.text('DNS-запросы'));
    await tester.pump();
    await tester.tap(find.text('Прямой выход'));
    await tester.pumpAndSettle();
    expect(current().effectiveDnsTarget.key, RouteTarget.direct.key);
    expect(current().dns.mode, DnsMode.proxy);
    expect(current().usesFakeDns, isFalse);
    await tester.tap(find.text('Клиент TUN'));
    await tester.pumpAndSettle();
    expect(current().effectiveDnsTarget.key, RouteTarget.direct.key);
    expect(current().dns.target.key, RouteTarget.direct.key);
    expect(state.rules, isEmpty);
  });

  testWidgets('connection modes are toggled independently on the panel', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(Vrout(initial: Routing.initial()));
    final graph = find.byType(RouteGraph);
    Routing state() => tester.widget<RouteGraph>(graph).routing;
    await tester.tap(find.text('Клиент TUN'));
    await tester.pump();
    expect(state().tun, isTrue);
    expect(state().systemProxy, isFalse);
    await tester.tap(find.text('Системный прокси'));
    await tester.pump();
    await tester.tap(find.text('Клиент TUN'));
    await tester.pump();
    expect(state().tun, isFalse);
    expect(state().systemProxy, isTrue);
    expect(
      tester.getCenter(find.byTooltip('Добавить правило')).dx,
      lessThan(tester.getCenter(find.byTooltip('Добавить выход')).dx),
    );
    expect(
      tester.getCenter(find.text('Подключить')).dy,
      lessThan(tester.getCenter(find.text('Панель')).dy),
    );
    expect(
      find.descendant(
        of: find.byType(Sidebar),
        matching: find.text('Подключить'),
      ),
      findsOneWidget,
    );
    final connection = find.ancestor(
      of: find.text('Подключить'),
      matching: find.byType(FilledButton),
    );
    expect(
      tester
          .widget<FilledButton>(connection)
          .style
          ?.backgroundColor
          ?.resolve({}),
      Palette.red,
    );
    expect(tester.getCenter(find.text('Остановлено').first).dx, 720);
    await tester.tap(find.text('Инструменты'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('О приложении'));
    await tester.pumpAndSettle();
    expect(find.text('Проверить обновление'), findsNWidgets(3));
    expect(find.text('@VexusVpn3bot'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    await tester.tap(find.byTooltip('Назад'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Общие'));
    await tester.pumpAndSettle();
    expect(find.text('Пинг'), findsOneWidget);
    expect(find.text('Тайм-аут пинга'), findsOneWidget);
    expect(find.text('Keepalive'), findsOneWidget);
    final switches = tester.widgetList<Switch>(find.byType(Switch));
    expect(switches.map((item) => item.value), [
      true,
      false,
      false,
      false,
      true,
      true,
    ]);
  });

  testWidgets(
    'modal forms keep actions available at narrow width and large RTL text',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 480));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final editor in const [
        DnsEditor(initial: DnsSettings()),
        RulePresetEditor(initial: RulePreset('fixture', '', [], [], [])),
        SubscriptionDialog(),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(2)),
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: editor,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(VroutDialog), findsOneWidget);
        expect(
          find
              .text(
                editor is SubscriptionDialog ? 'Импортировать' : 'Сохранить',
              )
              .hitTestable(),
          findsOneWidget,
        );
        expect(find.text('Отмена').hitTestable(), findsOneWidget);
      }
    },
  );

  testWidgets(
    'a short glass picker can scroll and dismiss by its close button',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 255));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: vroutTheme(),
          builder: (_, child) =>
              prism.LiquidGlassHost(enabled: true, child: child!),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showVroutDialog<void>(
                  context: context,
                  builder: (context) => PickerDialog(
                    title: 'Добавить правило',
                    icon: Icons.rule_rounded,
                    searchHint: 'Поиск по правилам',
                    noResults: 'Правила не найдены',
                    count: 16,
                    onSearch: (_) {},
                    itemBuilder: (_, index) =>
                        ListTile(title: Text('Правило $index')),
                  ),
                ),
                child: const Text('Открыть'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Открыть'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final dialog = find.byType(VroutDialog);
      expect(
        find.descendant(of: dialog, matching: find.byType(LiquidGlassLens)),
        findsOneWidget,
      );
      expect(find.byTooltip('Close dialog').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('Close dialog'));
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
    },
  );

  testWidgets('an anchored menu uses glass and updates the form selection', (
    tester,
  ) async {
    String? value;
    await tester.pumpWidget(
      MaterialApp(
        theme: vroutTheme(),
        builder: (_, child) =>
            prism.LiquidGlassHost(enabled: true, child: child!),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showVroutDialog<void>(
                context: context,
                builder: (_) => VroutDialog(
                  title: const Text('Rule'),
                  content: GlassSelect<String>(
                    initialValue: 'First',
                    items: const [
                      DropdownMenuItem(value: 'First', child: Text('First')),
                      DropdownMenuItem(value: 'Second', child: Text('Second')),
                    ],
                    onChanged: (next) => value = next,
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(LiquidGlassLens), findsOneWidget);
    await tester.tap(find.text('First'));
    await tester.pumpAndSettle();
    expect(find.byType(LiquidGlassLens), findsNWidgets(2));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(LiquidGlassLens), findsOneWidget);
    await tester.tap(find.text('First'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Second'));
    await tester.pumpAndSettle();
    expect(value, 'Second');
    expect(find.byType(LiquidGlassLens), findsOneWidget);
    expect(find.text('Second'), findsOneWidget);
  });

  testWidgets('offers an elevated relaunch when TUN is blocked', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var relaunch = false;
    messenger.setMockMethodCallHandler(WindowsNetwork.channel, (call) async {
      if (call.method == 'launchElevated') relaunch = true;
      return false;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(WindowsNetwork.channel, null),
    );
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      Vrout(initial: Routing.initial().copyWith(tun: true)),
    );
    await tester.tap(find.text('Подключить'));
    await tester.pumpAndSettle();
    final elevate = find.text('Запустить от имени администратора');
    expect(elevate, findsOneWidget);
    await tester.tap(elevate);
    await tester.pumpAndSettle();
    expect(relaunch, isTrue);
    expect(
      find.text('Запуск с правами администратора отменён.'),
      findsOneWidget,
    );
  }, skip: !Platform.isWindows);

  testWidgets(
    'shows statistics with request tabs and handles narrow large text',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 710));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Vrout(initial: Routing.initial()),
        ),
      );
      await tester.tap(find.text('Статистика'));
      await tester.pumpAndSettle();
      expect(find.text('Отдача'), findsWidgets);
      expect(find.text('Загрузка'), findsWidgets);
      expect(find.text('Память'), findsOneWidget);
      await tester.ensureVisible(find.text('0  DNS-запросы'));
      await tester.tap(find.text('0  DNS-запросы'));
      await tester.pumpAndSettle();
      expect(find.text('Домен'), findsOneWidget);
    },
  );
}

class _FixtureGeobases extends GeoRepository {
  _FixtureGeobases() : super('.');

  @override
  Future<List<GeoSource>> sources() async => GeoSource.defaults;

  @override
  Future<List<GeoCategory>> categories(GeoSource source) async => [
    (tag: source.kind == GeoKind.geosite ? 'ru' : 'us', count: 3),
  ];
}
