import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show AppExitResponse, AppExitType;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:prism_ui/liquid_glass.dart' as prism;

import 'app_preferences.dart';
import 'app_tools.dart';
import 'configuration_menu.dart';
import 'configurations.dart';
import 'core_options.dart';
import 'core_settings_page.dart';
import 'editor.dart';
import 'geobase_settings.dart';
import 'geobases.dart';
import 'github_updates.dart';
import 'glass_surface.dart';
import 'inbound_editor.dart';
import 'local_rules.dart';
import 'graph.dart';
import 'mihomo.dart';
import 'outputs.dart';
import 'pages.dart';
import 'quick_presets.dart';
import 'routing.dart';
import 'settings_page.dart';
import 'stats_page.dart';
import 'theme.dart';
import 'windows_network.dart';
import 'windows_apps.dart';
import 'window_chrome.dart';
import 'windows_update.dart';
import 'versions.dart';
import 'vrout_dialog.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  const preview = bool.fromEnvironment('VROUT_PREVIEW');
  final standard = File('$dataPath/settings.json');
  final file = preview ? File('$dataPath/settings-preview.json') : standard;
  final source = preview && !await file.exists() ? standard : file;
  var configurations = RoutingConfigurations.initial(Routing.initial());
  var preferences = const AppPreferences();
  String? warning;
  if (await source.exists()) {
    try {
      final saved =
          jsonDecode(await source.readAsString()) as Map<String, dynamic>;
      preferences = AppPreferences.fromJson(saved['preferences']);
      configurations = RoutingConfigurations.fromJson(
        saved,
        onRemovedOutput: () {
          warning ??= 'Маршруты Zapret перенесены на выход «Блок».';
        },
      );
    } catch (_) {
      warning = 'Не удалось прочитать настройки. Загружены начальные правила.';
    }
  }
  if (preferences.pingOptions == null) {
    preferences = preferences.copyWith(
      pingOptions: const CoreOptions().withPingFrom(
        configurations.selected.routing.options,
      ),
    );
  }
  final connectOnLaunch =
      preferences.autoConnect ||
      arguments.contains('--connect-after-update') ||
      (arguments.contains('--connect-tun') &&
          configurations.selected.routing.tun);
  if (Platform.isWindows && !preview) {
    try {
      if (preferences.runAsAdmin &&
          !arguments.contains('--elevation-attempted') &&
          !await WindowsNetwork.elevated() &&
          await WindowsNetwork.elevateOnStartup(reconnect: connectOnLaunch)) {
        exit(0);
      }
    } on PlatformException {
      warning ??= 'Не удалось запустить vrout от имени администратора.';
    }
    await WindowsTray.channel.invokeMethod<void>(
      'setStartInTray',
      preferences.startInTray,
    );
  }
  try {
    await Mihomo.recoverWindowsProxy();
  } catch (_) {
    warning ??= 'Не удалось восстановить предыдущие настройки прокси Windows.';
  }
  runApp(
    Vrout(
      initial: configurations.selected.routing,
      configurations: configurations,
      settings: file,
      warning: warning,
      preferences: preferences,
      connectOnLaunch: connectOnLaunch,
    ),
  );
}

class Vrout extends StatefulWidget {
  const Vrout({
    super.key,
    required this.initial,
    this.configurations,
    this.settings,
    this.warning,
    this.preferences = const AppPreferences(),
    this.connectOnLaunch = false,
  });
  final Routing initial;
  final RoutingConfigurations? configurations;
  final File? settings;
  final String? warning;
  final bool connectOnLaunch;
  final AppPreferences preferences;

  @override
  State<Vrout> createState() => _VroutState();
}

class _VroutState extends State<Vrout> {
  late AppPreferences preferences = widget.preferences;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'vrout',
    debugShowCheckedModeBanner: false,
    locale: preferences.language.locale,
    supportedLocales: [
      for (final language in AppLanguage.values) ?language.locale,
    ],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    themeAnimationDuration: Duration.zero,
    theme: appearanceTheme(Brightness.dark),
    builder: (context, child) {
      final scale = preferences.textScale;
      final navigator = scale == null
          ? child!
          : MediaQuery.withClampedTextScaling(
              minScaleFactor: scale,
              maxScaleFactor: scale,
              child: child!,
            );
      final glassEnabled = preferences.glass != GlassLevel.none;
      return prism.LiquidGlassScope(
        enabled: glassEnabled,
        quality: preferences.glass == GlassLevel.maximum
            ? prism.LiquidGlassQuality.ultra
            : prism.LiquidGlassQuality.standard,
        child: prism.LiquidGlassHost(enabled: glassEnabled, child: navigator),
      );
    },
    home: Workspace(
      initial: widget.initial,
      configurations: widget.configurations,
      settings: widget.settings,
      warning: widget.warning,
      connectOnLaunch: widget.connectOnLaunch,
      preferences: preferences,
      onPreferences: (value) => setState(() => preferences = value),
    ),
  );

  ThemeData appearanceTheme(Brightness brightness) => vroutTheme(
    brightness: brightness,
    accent: preferences.seed,
    fontFamily: preferences.fontFamily,
    backgroundColor: preferences.backgroundColor,
    surfaceColor: preferences.surfaceColor,
    glass: preferences.glass.index,
    blurSidebar: preferences.sidebarBlur,
  );
}

class Workspace extends StatefulWidget {
  const Workspace({
    super.key,
    required this.initial,
    this.configurations,
    this.settings,
    this.warning,
    this.connectOnLaunch = false,
    this.preferences = const AppPreferences(),
    this.onPreferences,
  });
  final Routing initial;
  final RoutingConfigurations? configurations;
  final File? settings;
  final String? warning;
  final bool connectOnLaunch;
  final AppPreferences preferences;
  final ValueChanged<AppPreferences>? onPreferences;

  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  late RoutingConfigurations configurations =
      widget.configurations ?? RoutingConfigurations.initial(widget.initial);
  Routing get routing => configurations.selected.routing;
  late final Mihomo core = Mihomo(() {
    if (mounted && !closing) {
      setState(() {});
      unawaited(syncTray('syncTrayStatus', core.running));
    }
  });
  late final AppLifecycleListener lifecycle;
  late String? notice = widget.warning;
  Section section = Section.panel;
  final _graphCameras = <String, RouteGraphCamera>{};
  ToolPage? toolPage;
  bool? collapsed;
  bool busy = false;
  bool switching = false;
  bool get canSwitch => !busy && !importing && pinging.isEmpty;
  bool dataNeedsApply = false;
  bool get dirty =>
      dataNeedsApply ||
      core.activeRouting?.sameConfigurationAs(routing) == false;
  bool importing = false;
  bool closing = false;
  bool needsElevation = false;
  final delays = <String, int?>{};
  final pinging = <String>{};
  Future<void> writes = Future.value();
  final github = GithubUpdates();
  final geobases = GeoRepository(dataPath);
  Future<List<WindowsApp>>? appScan;
  Map<String, WindowsApp> detectedApps = {};
  late final updater = WindowsUpdate(github, Directory('$dataPath/updates'));
  late final catalogFile = File('$dataPath/rule-catalog.json');
  final releases = <UpdateComponent, BinaryRelease>{};
  final checkErrors = <UpdateComponent>{};
  final checkingUpdates = <UpdateComponent>{};
  RuleCatalog? catalog;
  List<LocalRule> localRules = const [];
  String? installedRulesVersion;
  String? installedCoreVersion;
  Timer? updateTimer;
  Future<void>? updateCheck;
  late final Future<void> initialCatalog;

  Map<UpdateComponent, String> get installedVersions => {
    UpdateComponent.app: vroutVersion,
    UpdateComponent.core: ?(installedCoreVersion ?? core.version),
    UpdateComponent.rules: ?(installedRulesVersion ?? catalog?.version),
  };

  Map<UpdateComponent, String> get availableVersions => {
    for (final entry in releases.entries)
      if (entry.value.newerThan(
        entry.key == UpdateComponent.rules
            ? installedRulesVersion
            : installedVersions[entry.key],
      ))
        entry.key: entry.value.version,
  };

  @override
  void initState() {
    super.initState();
    if (widget.settings != null) {
      installedRulesVersion = LocalRule.installedPack(dataPath)?.version;
      unawaited(syncTray('setMinimizeToTray', widget.preferences.closeToTray));
      if (configurations.items.any(
        (item) => item.routing.rules.any(
          (rule) => rule.kind == RuleKind.process && rule.icon == null,
        ),
      )) {
        loadWindowsApps().ignore();
      }
    }
    initialCatalog = Future.wait([loadCatalog(), loadLocalRules()]);
    if (widget.settings != null) {
      unawaited(refreshUpdates());
      updateTimer = Timer.periodic(
        const Duration(minutes: 30),
        (_) => unawaited(refreshUpdates()),
      );
    }
    lifecycle = AppLifecycleListener(
      onExitRequested: () async {
        if (busy || importing || pinging.isNotEmpty) {
          await syncTray('cancelExit', false);
          message('Дождитесь окончания операции.');
          return AppExitResponse.cancel;
        }
        closing = true;
        await writes;
        try {
          await core.stop();
        } catch (_) {
          // The proxy snapshot will be retried on the next launch.
        }
        return AppExitResponse.exit;
      },
    );
    if (widget.connectOnLaunch) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(toggleCore());
      });
    }
  }

  @override
  void dispose() {
    closing = true;
    lifecycle.dispose();
    updateTimer?.cancel();
    github.close();
    unawaited(core.stop().catchError((Object _) {}));
    super.dispose();
  }

  void navigate(Section target) => setState(() {
    section = target;
    if (target == Section.tools) toolPage = null;
  });

  void openTool(ToolPage? page) => setState(() {
    section = Section.tools;
    toolPage = page;
  });

  void openNetworkCheck() => showVroutDialog<void>(
    context: context,
    builder: (_) => NetworkTools(activeRouting: core.activeRouting),
  );

  Future<void> syncTray(String command, bool value) async {
    if (!Platform.isWindows) return;
    try {
      await WindowsTray.channel.invokeMethod<void>(command, value);
    } on MissingPluginException {
      // The Windows runner is unavailable during widget tests.
    } on PlatformException {
      message('Не удалось обновить настройки трея.');
    }
  }

  void updatePreferences(AppPreferences value) {
    if (!identical(value.pingOptions, widget.preferences.pingOptions)) {
      delays.clear();
    }
    if (value.closeToTray != widget.preferences.closeToTray) {
      unawaited(syncTray('setMinimizeToTray', value.closeToTray));
    }
    widget.onPreferences?.call(value);
    persistSettings(configurations, value);
  }

  Future<void> openQuickPreset() async {
    if (!canSwitch) return;
    if (routing.profiles.every((profile) => profile.nodes.isEmpty)) {
      message('Добавьте подписку с серверами во вкладке «Профили».');
      return;
    }
    final next = await showVroutDialog<Routing>(
      context: context,
      builder: (_) => QuickPresetDialog(routing: routing),
    );
    if (!mounted || next == null || !canSwitch) return;
    save(next);
    navigate(Section.panel);
    message('Пресет применён к схеме.');
  }

  Future<void> loadCatalog() async {
    RuleCatalog? loaded;
    if (widget.settings != null) {
      try {
        final managed = LocalRule.installedPack(dataPath);
        final source = managed == null
            ? catalogFile
            : File('${managed.root}/starter-catalog.json');
        loaded = RuleCatalog.decode(await source.readAsString());
      } catch (_) {
        // The bundled catalog is available on first launch and after a cache error.
      }
    }
    if (mounted && catalog == null && loaded != null) {
      setState(() => catalog = loaded);
      updateReadyRules(loaded);
    }
  }

  Future<void> loadLocalRules() async {
    if (widget.settings == null) return;
    try {
      final loaded = await LocalRule.load(dataPath);
      loaded.sort((first, second) {
        if ((first.icon != null) != (second.icon != null)) {
          return first.icon != null ? -1 : 1;
        }
        if (first.group != second.group) {
          return second.group.compareTo(first.group);
        }
        return first.name.compareTo(second.name);
      });
      if (mounted) setState(() => localRules = loaded);
    } catch (_) {
      if (mounted) message('Не удалось прочитать локальный каталог правил.');
    }
  }

  Future<void> refreshCoreVersion() async {
    final configured = routing.corePath;
    String? version;
    try {
      final path = await Mihomo.findCore(configured);
      if (path != null) {
        version = await WindowsUpdate.versionOf(path);
        final bundled = bundledMihomo;
        if (await bundled.exists() &&
            await FileSystemEntity.identical(path, bundled.path) &&
            version == bundledCoreVersion.split('-').first) {
          version = bundledCoreVersion;
        }
      }
    } on Exception {
      // A custom core can report its version through the API after it starts.
    }
    if (mounted && routing.corePath == configured) {
      setState(() => installedCoreVersion = version);
    }
  }

  Future<void> refreshUpdates() => updateCheck ??= Future.wait<void>([
    refreshCoreVersion(),
    for (final component in UpdateComponent.values)
      if (Platform.isWindows || component == UpdateComponent.rules)
        checkUpdate(component),
  ]).then<void>((_) {}).whenComplete(() => updateCheck = null);

  Future<void> checkUpdate(UpdateComponent component) async {
    try {
      final release = await github.latestBinary(
        component,
        appInstaller: WindowsUpdate.isInstalled,
      );
      if (mounted) {
        setState(() {
          releases[component] = release;
          checkErrors.remove(component);
        });
      }
    } on Exception {
      if (mounted) {
        setState(() {
          releases.remove(component);
          checkErrors.add(component);
        });
      }
    }
  }

  Future<void> openUpdate(UpdateComponent component) async {
    if (!Platform.isWindows && component != UpdateComponent.rules) {
      try {
        await WindowsNetwork.openUrl(
          'https://github.com/${component.owner}/${component.repo}/releases',
        );
      } on Exception {
        message('Не удалось открыть страницу релизов.');
      }
      return;
    }
    if (busy || importing || pinging.isNotEmpty || checkingUpdates.isNotEmpty) {
      return;
    }
    setState(() => checkingUpdates.add(component));
    await (updateCheck ?? checkUpdate(component));
    if (mounted) setState(() => checkingUpdates.remove(component));
    if (!mounted || busy || importing || pinging.isNotEmpty) return;
    final installed = installedVersions[component] ?? '—';
    final available = availableVersions[component];
    final notes = releases[component]?.notes ?? '';
    final approved = await showVroutDialog<bool>(
      context: context,
      builder: (dialog) => VroutDialog(
        title: Text(component.localized(dialog)),
        icon: Icons.system_update_alt_rounded,
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                uiText(
                  dialog,
                  'Установленная версия $installed',
                  'Installed version $installed',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                available != null
                    ? uiText(
                        dialog,
                        'Доступна версия $available',
                        'Version $available is available',
                      )
                    : checkErrors.contains(component)
                    ? uiText(
                        dialog,
                        'Не удалось проверить обновления на GitHub.',
                        'Could not check GitHub for updates.',
                      )
                    : uiText(dialog, 'Обновлений нет.', 'You are up to date.'),
              ),
              if (available != null && notes.isNotEmpty) ...[
                const SizedBox(height: 16),
                SelectableText(notes),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(
              available == null
                  ? uiText(dialog, 'Закрыть', 'Close')
                  : uiText(dialog, 'Отмена', 'Cancel'),
            ),
          ),
          if (available != null)
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(uiText(dialog, 'Обновить', 'Update')),
            ),
        ],
      ),
    );
    if (mounted && approved == true) await installUpdate(component);
  }

  Future<void> installUpdate(UpdateComponent component) async {
    if (busy || importing || pinging.isNotEmpty) return;
    setState(() => busy = true);
    try {
      switch (component) {
        case UpdateComponent.rules:
          final release = releases[component]!;
          await updater.installRules(release, dataPath);
          final pack = LocalRule.installedPack(dataPath)!;
          final next = RuleCatalog.decode(
            await File('${pack.root}/starter-catalog.json').readAsString(),
          );
          await loadLocalRules();
          if (!mounted) return;
          setState(() {
            installedRulesVersion = pack.version;
            catalog = next;
            dataNeedsApply =
                dataNeedsApply ||
                core.activeRouting?.rules.any(
                      (rule) => rule.enabled && rule.kind == RuleKind.ready,
                    ) ==
                    true;
          });
          updateReadyRules(next);
          message(
            'Списки правил обновлены до ${pack.version}.'
            '${dataNeedsApply ? ' Нажмите «Применить схему».' : ''}',
          );
        case UpdateComponent.core:
          final release = releases[component]!;
          final path = await updater.installCore(release);
          if (core.activeRouting case final active?) {
            await core.replace(active.copyWith(corePath: path));
          }
          if (!mounted) return;
          save(routing.copyWith(corePath: path));
          setState(() => installedCoreVersion = release.version);
          message('Ядро обновлено до ${release.version}.');
        case UpdateComponent.app:
          final stage = await updater.prepareApp(releases[component]!);
          final active = core.activeRouting;
          await writes;
          await core.stop();
          try {
            await updater.launchInstaller(stage, reconnect: active != null);
          } catch (_) {
            if (active != null) await core.start(active);
            rethrow;
          }
          closing = true;
          await syncTray('setMinimizeToTray', false);
          await ServicesBinding.instance.exitApplication(AppExitType.required);
      }
    } catch (error) {
      message(
        error is FormatException || error is MihomoException
            ? error.toString()
            : 'Не удалось обновить «${component.label}».',
      );
    } finally {
      if (mounted && !closing) setState(() => busy = false);
    }
  }

  void updateReadyRules(RuleCatalog next) {
    final entries = {for (final item in next.items) item.id: item.entries};
    var changed = false;
    final updated = configurations.mapRoutes((route) {
      final rules = [
        for (final rule in route.rules)
          if (entries[rule.value] case final List<String> current
              when rule.kind == RuleKind.ready &&
                  !listEquals(rule.entries, current))
            rule.withEntries(current)
          else
            rule,
      ];
      if (listEquals(route.rules, rules)) return route;
      changed = true;
      return route.copyWith(rules: rules);
    });
    if (changed) commitConfigurations(updated);
  }

  void message(String text) {
    if (mounted && !closing) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  void save(Routing next) {
    commitConfigurations(configurations.update(next));
  }

  void commitConfigurations(RoutingConfigurations next) {
    final nextRoute = next.selected.routing;
    setState(() {
      if (configurations.selectedId != next.selectedId ||
          routing.corePath != nextRoute.corePath ||
          routing.networkInterface != nextRoute.networkInterface ||
          routing.options != nextRoute.options) {
        delays.clear();
      }
      final ids = next.items.map((item) => item.id).toSet();
      _graphCameras.removeWhere((id, _) => !ids.contains(id));
      configurations = next;
    });
    persistSettings(next, widget.preferences);
  }

  void persistSettings(RoutingConfigurations next, AppPreferences preferences) {
    final file = widget.settings;
    if (file == null) return;
    writes = writes.then((_) async {
      try {
        await file.parent.create(recursive: true);
        final temp = File('${file.path}.tmp');
        await temp.writeAsString(
          jsonEncode({...next.toJson(), 'preferences': preferences}),
          flush: true,
        );
        await temp.rename(file.path);
      } catch (_) {
        message('Не удалось сохранить настройки на диск.');
      }
    });
  }

  Future<void> changeConfiguration(
    RoutingConfigurations Function(RoutingConfigurations) change,
  ) async {
    if (!canSwitch) return;
    setState(() {
      switching = busy = true;
      notice = null;
      needsElevation = false;
    });
    try {
      await initialCatalog;
      if (!mounted) return;
      final next = change(configurations);
      if (core.activeRouting case final active?) {
        if (next.selectedId != configurations.selectedId &&
            (!active.sameConfigurationAs(next.selected.routing) ||
                dataNeedsApply)) {
          await core.replace(next.selected.routing);
          dataNeedsApply = false;
        }
      }
      if (mounted) commitConfigurations(next);
    } on MihomoException catch (error) {
      if (mounted) {
        setState(
          () => notice = error.needsElevation
              ? 'Для этой конфигурации нужен TUN. Отключите текущую, выберите новую и подключитесь.'
              : error.message,
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => notice = 'Не удалось переключить конфигурацию.');
      }
    } finally {
      if (mounted) setState(() => switching = busy = false);
    }
  }

  Future<void> editConfiguration(
    ConfigurationAction action, [
    String? id,
  ]) async {
    if (!canSwitch) return;
    final current = id == null
        ? configurations.selected
        : configurations.items.where((item) => item.id == id).firstOrNull;
    if (current == null) return;
    if (action == ConfigurationAction.remove) {
      if (configurations.items.length == 1) return;
      final nextName = configurations.items
          .firstWhere((item) => item.id != current.id)
          .name;
      final approved = await showVroutDialog<bool>(
        context: context,
        builder: (dialog) => VroutDialog(
          title: const Text('Удалить конфигурацию?'),
          destructive: true,
          icon: Icons.delete_outline_rounded,
          content: Text(
            core.running && current.id == configurations.selectedId
                ? '«${current.name}» будет удалена. Подключение переключится на «$nextName».'
                : '«${current.name}» будет удалена.',
            style: caption,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Отмена'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Palette.red),
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Удалить'),
            ),
          ],
        ),
      );
      if (mounted && approved == true) {
        await changeConfiguration((state) => state.remove(current.id));
      }
      return;
    }
    final rename = action == ConfigurationAction.rename;
    final duplicate = action == ConfigurationAction.duplicate;
    final names = {
      for (final item in configurations.items)
        if (!rename || item.id != current.id) item.name.toLowerCase(),
    };
    var name = rename ? current.name : '';
    final form = GlobalKey<FormState>();
    final result = await showVroutDialog<String>(
      context: context,
      builder: (dialog) {
        void submit() {
          if (form.currentState!.validate()) Navigator.pop(dialog, name.trim());
        }

        return VroutDialog(
          title: Text(action.label),
          icon: action.icon,
          content: Form(
            key: form,
            child: TextFormField(
              initialValue: name,
              autofocus: true,
              maxLength: 60,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(labelText: 'Название'),
              onChanged: (value) => name = value,
              onFieldSubmitted: (_) => submit(),
              validator: (value) {
                final title = value?.trim() ?? '';
                if (title.isEmpty) return 'Введите название.';
                if (names.contains(title.toLowerCase())) {
                  return 'Такое название уже используется.';
                }
                return null;
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: submit,
              child: Text(rename ? 'Сохранить' : 'Создать'),
            ),
          ],
        );
      },
    );
    if (!mounted || result == null) return;
    final keepSelected = duplicate || (core.running && !rename);
    await changeConfiguration((state) {
      if (rename) return state.rename(result, configurationId: current.id);
      return state.add(
        result,
        copyOf: duplicate ? current.id : null,
        selectNew: !keepSelected,
      );
    });
    if (keepSelected &&
        configurations.items.any((item) => item.name == result)) {
      message('Конфигурация «$result» создана.');
    }
  }

  Future<void> toggleCore({
    bool apply = false,
    Routing? inputs,
    bool? tunInput,
  }) async {
    if (busy) return;
    final snapshot = inputs ?? routing;
    setState(() {
      busy = true;
      notice = null;
      needsElevation = false;
    });
    try {
      if (apply) {
        await core.replace(snapshot);
      } else if (core.running) {
        await core.stop();
      } else {
        await core.start(snapshot);
      }
      dataNeedsApply = false;
      if (mounted && inputs != null) {
        save(
          routing.copyWith(
            tun: tunInput == true ? inputs.tun : null,
            systemProxy: tunInput == false ? inputs.systemProxy : null,
          ),
        );
      }
    } on MihomoException catch (error) {
      if (mounted) {
        if (inputs != null && error.needsElevation) {
          save(
            routing.copyWith(
              tun: tunInput == true ? inputs.tun : null,
              systemProxy: tunInput == false ? inputs.systemProxy : null,
            ),
          );
        }
        setState(() {
          notice = error.message;
          needsElevation = error.needsElevation;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => notice = 'Не удалось запустить или остановить mihomo.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void toggleInput({required bool tun}) {
    if (busy) return;
    final next = tun
        ? routing.copyWith(tun: !routing.tun)
        : routing.copyWith(systemProxy: !routing.systemProxy);
    if (core.activeRouting case final active?) {
      if (tun
          ? active.tun != next.tun
          : active.systemProxy != next.systemProxy) {
        final dnsTarget = next.effectiveDnsTarget;
        final needsProfile =
            tun && next.tun && dnsTarget.isVpn && !active.available(dnsTarget);
        unawaited(
          toggleCore(
            apply: true,
            inputs: active.copyWith(
              tun: tun ? next.tun : null,
              systemProxy: tun ? null : next.systemProxy,
              dns: tun ? next.dns : null,
              profiles: needsProfile
                  ? [
                      ...active.profiles.where(
                        (profile) => profile.id != dnsTarget.profile,
                      ),
                      ...next.profiles.where(
                        (profile) => profile.id == dnsTarget.profile,
                      ),
                    ]
                  : null,
            ),
            tunInput: tun,
          ),
        );
        return;
      }
    }
    save(next);
    if (!next.tun && needsElevation) {
      setState(() {
        notice = null;
        needsElevation = false;
      });
    }
  }

  Future<List<WindowsApp>> loadWindowsApps() => appScan ??= scanWindowsApps()
      .then((apps) {
        if (mounted) {
          setState(() {
            detectedApps = {
              for (final app in apps) app.process.toLowerCase(): app,
            };
          });
        }
        return apps;
      })
      .whenComplete(() {
        appScan = null;
      });

  Future<void> addRule() async {
    final choice = await showVroutDialog<Object>(
      context: context,
      builder: (dialog) => RulePicker(
        presets: routing.rulePresets,
        geobases: geobases,
        scanApps: loadWindowsApps,
        onRules: () {
          Navigator.pop(dialog);
          navigate(Section.rules);
        },
        onGeobases: () {
          Navigator.pop(dialog);
          openTool(ToolPage.geobases);
        },
      ),
    );
    if (!mounted || choice == null) return;
    final (title, kind, value, entries) = switch (choice) {
      WindowsApp app => (
        app.name,
        RuleKind.process,
        app.process,
        const <String>[],
      ),
      GeoSelection geo => (
        geo.category.tag.toUpperCase(),
        RuleKind.geo,
        GeoReference(geo.source.id, geo.category.tag).toString(),
        const <String>[],
      ),
      RulePreset rule => (
        rule.name,
        RuleKind.preset,
        rule.id,
        const <String>[],
      ),
      _ => throw StateError('Unknown rule choice'),
    };
    saveRule(
      RouteRule(
        DateTime.now().microsecondsSinceEpoch.toString(),
        title,
        kind,
        value,
        RouteTarget.unassigned,
        enabled: false,
        entries: entries,
        icon: choice is WindowsApp ? choice.icon : null,
      ),
    );
  }

  Future<void> relaunchElevated() async {
    if (busy) return;
    if (pinging.isNotEmpty) {
      message('Дождитесь окончания замера задержки.');
      return;
    }
    final previous = core.activeRouting;
    setState(() => busy = true);
    var launched = false;
    try {
      await writes;
      await core.stop();
      launched = await WindowsNetwork.relaunchElevated();
      if (launched) {
        closing = true;
        await syncTray('setMinimizeToTray', false);
        await ServicesBinding.instance.exitApplication(AppExitType.required);
        return;
      }
      if (mounted) {
        setState(() => notice = 'Запуск с правами администратора отменён.');
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => notice = 'Не удалось запустить vrout от имени администратора.',
        );
      }
    } finally {
      if (!launched && previous != null && !core.running) {
        try {
          await core.start(previous);
        } catch (_) {
          if (mounted) {
            message('Предыдущее подключение не удалось восстановить.');
          }
        }
      }
      if (mounted && !closing) setState(() => busy = false);
    }
  }

  Future<void> editInbound([ProxyInbound? existing]) async {
    if (busy) return;
    final result = await showVroutDialog<ProxyInbound>(
      context: context,
      builder: (_) => InboundEditor(
        initial:
            existing ??
            ProxyInbound(
              id: DateTime.now().microsecondsSinceEpoch.toString(),
              name: '',
              protocol: InboundProtocol.socks,
              address: '127.0.0.1',
              port: 0,
            ),
        validatePort: (inbound) async {
          if (inbound.port == routing.port ||
              routing.inbounds.any(
                (item) => item.id != inbound.id && item.port == inbound.port,
              )) {
            return 'Порт ${inbound.port} уже назначен другому входу.';
          }
          try {
            await core.checkInboundPort(inbound);
            return null;
          } on MihomoException catch (error) {
            return error.message;
          } catch (_) {
            return 'Не удалось проверить порт ${inbound.port}.';
          }
        },
      ),
    );
    if (!mounted || result == null) return;
    save(
      routing.copyWith(
        inbounds: [
          for (final inbound in routing.inbounds)
            if (inbound.id == result.id) result else inbound,
          if (existing == null) result,
        ],
      ),
    );
  }

  Future<void> removeInbound(ProxyInbound inbound) async {
    if (busy) return;
    final approved = await showVroutDialog<bool>(
      context: context,
      builder: (dialog) => VroutDialog(
        title: const Text('Удалить вход?'),
        destructive: true,
        icon: Icons.delete_outline_rounded,
        content: Text(inbound.name, style: caption),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (mounted && approved == true) {
      save(
        routing.copyWith(
          inbounds: routing.inbounds
              .where((item) => item.id != inbound.id)
              .toList(),
        ),
      );
    }
  }

  Future<void> addOutput() async {
    final target = await showVroutDialog<RouteTarget>(
      context: context,
      builder: (dialog) => OutputPicker(
        routing: routing,
        delays: delays,
        pinging: pinging,
        onPing: ping,
        onProfiles: () {
          Navigator.pop(dialog);
          navigate(Section.profiles);
        },
      ),
    );
    if (mounted && target != null) place(target);
  }

  Future<void> ping(RouteTarget target) async {
    if (pinging.contains(target.key)) return;
    final snapshot = routing;
    final pingOptions = widget.preferences.pingOptions;
    setState(() => pinging.add(target.key));
    int? delay;
    try {
      delay = await core.measureDelay(
        pingOptions == null
            ? snapshot
            : snapshot.copyWith(
                options: snapshot.options.withPingFrom(pingOptions),
              ),
        target,
      );
    } on UnsupportedDelayOptions catch (error) {
      if (mounted) message(error.message);
    } catch (_) {
      // An unsuccessful check is shown without a fabricated latency.
    }
    if (mounted) {
      setState(() {
        pinging.remove(target.key);
        if (routing.corePath == snapshot.corePath &&
            routing.networkInterface == snapshot.networkInterface &&
            identical(routing.options, snapshot.options) &&
            identical(pingOptions, widget.preferences.pingOptions)) {
          delays[target.key] = delay;
        }
      });
    }
  }

  void saveRule(RouteRule rule) {
    final list = [...routing.rules];
    final at = list.indexWhere((entry) => entry.id == rule.id);
    if (at < 0) {
      list.add(rule);
    } else {
      list[at] = rule;
    }
    save(routing.copyWith(rules: list));
    message('Правило сохранено');
  }

  void moveRule(RouteRule rule, int delta) {
    final items = [...routing.rules];
    final at = items.indexWhere((item) => item.id == rule.id);
    final next = at + delta;
    if (at < 0 || next < 0 || next >= items.length) return;
    items.insert(next, items.removeAt(at));
    save(routing.copyWith(rules: items));
  }

  Future<void> editPreset([RulePreset? existing]) async {
    final preset = await showVroutDialog<RulePreset>(
      context: context,
      builder: (_) => RulePresetEditor(
        initial:
            existing ??
            RulePreset(
              DateTime.now().microsecondsSinceEpoch.toString(),
              '',
              [],
              [],
              [],
            ),
      ),
    );
    if (!mounted || preset == null) return;
    save(
      routing.copyWith(
        rulePresets: [
          for (final item in routing.rulePresets)
            if (item.id == preset.id) preset else item,
          if (existing == null) preset,
        ],
      ),
    );
  }

  Future<void> editDns() async {
    final dns = await showVroutDialog<DnsSettings>(
      context: context,
      builder: (dialog) => DnsEditor(
        initial: routing.dns,
        onAdvanced: () {
          Navigator.pop(dialog);
          openTool(ToolPage.dns);
        },
      ),
    );
    if (mounted && dns != null) {
      save(routing.copyWith(dns: dns.withTarget(routing.dns.target)));
    }
  }

  Future<void> removePreset(RulePreset preset) async {
    if (configurations.items.any(
      (item) => item.routing.rules.any(
        (rule) => rule.kind == RuleKind.preset && rule.value == preset.id,
      ),
    )) {
      message(
        'Правило используется в одной из схем. Сначала удалите его блоки.',
      );
      return;
    }
    final remove = await showVroutDialog<bool>(
      context: context,
      builder: (dialog) => VroutDialog(
        title: Text('Удалить «${preset.name}»?'),
        icon: Icons.delete_outline_rounded,
        destructive: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (!mounted || remove != true) return;
    save(
      routing.copyWith(
        rulePresets: [
          for (final item in routing.rulePresets)
            if (item.id != preset.id) item,
        ],
      ),
    );
  }

  Future<void> editRule([RouteRule? rule]) async {
    if (rule != null &&
        (rule.kind == RuleKind.ready || rule.kind == RuleKind.geo)) {
      final local = LocalRule.isLocal(rule.value);
      final preview = rule.kind == RuleKind.geo
          ? geobases.sources().then((sources) {
              final reference = GeoReference.parse(rule.value);
              final source = sources
                  .where((item) => item.id == reference?.sourceId)
                  .firstOrNull;
              if (source == null || reference == null) return <String>[];
              return [source.name, 'Категория: ${reference.tag.toUpperCase()}'];
            })
          : local
          ? LocalRule.preview(rule.value, dataPath)
          : Future.value(rule.entries);
      await showVroutDialog<void>(
        context: context,
        builder: (dialog) => VroutDialog(
          title: Text(rule.title),
          icon: Icons.list_alt_rounded,
          scrollBody: false,
          content: SizedBox(
            width: 440,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 300),
              child: FutureBuilder<List<String>>(
                future: preview,
                builder: (context, snapshot) {
                  final entries = snapshot.data;
                  if (entries == null) {
                    return Text(
                      snapshot.hasError
                          ? 'Не удалось прочитать список.'
                          : 'Читаем список…',
                    );
                  }
                  if (entries.isEmpty) {
                    return const Text('Файл списка отсутствует.');
                  }
                  return ListView.builder(
                    shrinkWrap: true,
                    itemCount:
                        entries.length +
                        (local && entries.length == 100 ? 1 : 0),
                    itemBuilder: (context, index) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Text(
                        index == entries.length
                            ? 'Показаны первые 100 условий'
                            : entries[index],
                        style: mono,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          actions: [
            IconButton(
              tooltip: 'Поднять приоритет',
              onPressed: () => moveRule(rule, -1),
              icon: const Icon(Icons.arrow_upward_rounded),
            ),
            IconButton(
              tooltip: 'Снизить приоритет',
              onPressed: () => moveRule(rule, 1),
              icon: const Icon(Icons.arrow_downward_rounded),
            ),
            TextButton(
              onPressed: () {
                save(
                  routing.copyWith(
                    rules: routing.rules
                        .where((item) => item.id != rule.id)
                        .toList(),
                  ),
                );
                Navigator.pop(dialog);
              },
              child: const Text('Удалить блок'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Закрыть'),
            ),
          ],
        ),
      );
      return;
    }
    final draft =
        rule ??
        RouteRule(
          DateTime.now().microsecondsSinceEpoch.toString(),
          '',
          RuleKind.preset,
          '',
          RouteTarget.unassigned,
          enabled: false,
        );
    final result = await showVroutDialog<RouteRule>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, refresh) => RuleEditor(
          routing: routing,
          initial: draft,
          onOpenPresets: () {
            Navigator.pop(dialog);
            navigate(Section.rules);
          },
          onSave: (result) => Navigator.pop(dialog, result),
          onMove: rule == null
              ? null
              : (delta) => refresh(() => moveRule(rule, delta)),
          onRemove: rule == null
              ? null
              : () {
                  save(
                    routing.copyWith(
                      rules: routing.rules
                          .where((item) => item.id != rule.id)
                          .toList(),
                    ),
                  );
                  Navigator.pop(dialog);
                },
        ),
      ),
    );
    if (mounted && result != null) saveRule(result);
  }

  void place(RouteTarget target) {
    if (!routing.available(target) ||
        routing.graphTargets.any((item) => item.key == target.key)) {
      return;
    }
    save(
      routing.copyWith(
        placed: [...routing.graphTargets.where((item) => item.isVpn), target],
      ),
    );
  }

  void connect(String id, RouteTarget target) {
    if (id == dnsRuleId) {
      save(routing.copyWith(dns: routing.dns.withTarget(target)));
      if (!routing.tun && target.key != RouteTarget.direct.key) {
        message('Выход DNS сохранён и включится вместе с TUN.');
      }
      return;
    }
    if (id == fallbackId) {
      save(routing.copyWith(fallback: target));
      return;
    }
    save(
      routing.copyWith(
        rules: [
          for (final rule in routing.rules)
            if (rule.id == id)
              rule.withTarget(
                target,
                enabled: rule.enabled || !routing.available(rule.target),
              )
            else
              rule,
        ],
      ),
    );
  }

  void removeOutput(RouteTarget target) {
    save(
      routing.copyWith(
        placed: routing.placed.where((item) => item.key != target.key).toList(),
        rules: [
          for (final rule in routing.rules)
            if (rule.target.key == target.key)
              rule.withTarget(RouteTarget.unassigned, enabled: false)
            else
              rule,
        ],
        fallback: routing.fallback.key == target.key
            ? RouteTarget.block
            : routing.fallback,
        dns: routing.dns.target.key == target.key
            ? routing.dns.withTarget(RouteTarget.block)
            : routing.dns,
      ),
    );
  }

  Future<void> importProfile([
    Subscription? existing,
    bool edit = false,
  ]) async {
    if (importing) return;
    final details = existing == null || edit
        ? await showVroutDialog<SubscriptionDetails>(
            context: context,
            builder: (_) => SubscriptionDialog(profile: existing),
          )
        : existing.details;
    if (!mounted || details == null || importing) return;
    setState(() => importing = true);
    try {
      final profile = await Mihomo.import(
        corePath: routing.corePath,
        id: existing?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        name: details.name,
        url: details.url,
        userAgent: details.userAgent,
        sendHwid: details.sendHwid,
      );
      if (!mounted) return;
      final profiles = [...routing.profiles];
      final index = profiles.indexWhere((item) => item.id == profile.id);
      if (index < 0) {
        profiles.add(profile);
      } else {
        profiles[index] = profile;
      }
      save(routing.copyWith(profiles: profiles));
      message('Загружено серверов: ${profile.nodes.length}');
    } on MihomoException catch (error) {
      message(error.message);
    } catch (_) {
      message('Не удалось обработать подписку.');
    } finally {
      if (mounted) setState(() => importing = false);
    }
  }

  Future<void> removeProfile(Subscription profile) async {
    final approved = await showVroutDialog<bool>(
      context: context,
      builder: (dialog) => VroutDialog(
        title: const Text('Удалить подписку?'),
        icon: Icons.delete_outline_rounded,
        destructive: true,
        content: const Text(
          'Правила с её серверами потребуют нового назначения.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (!mounted || approved != true) return;
    save(
      routing.copyWith(
        profiles: routing.profiles
            .where((item) => item.id != profile.id)
            .toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final canExpand = constraints.maxWidth >= 560;
      final hasDock = !canExpand;
      final floatingDock = widget.preferences.dock == DockPlacement.floating;
      final compact = !canExpand || (collapsed ?? constraints.maxWidth < 940);
      final reduceMotion = MediaQuery.disableAnimationsOf(context);
      final motion =
          reduceMotion && widget.preferences.tabMotion == TabMotion.slide
          ? TabMotion.fade
          : widget.preferences.tabMotion;
      final actions = <AppHotkey, VoidCallback>{
        AppHotkey.connection: () {
          if (!busy && !importing && pinging.isEmpty) unawaited(toggleCore());
        },
        AppHotkey.panel: () => navigate(Section.panel),
        AppHotkey.tools: () => navigate(Section.tools),
        AppHotkey.sidebar: () {
          if (canExpand) setState(() => collapsed = !compact);
        },
      };
      return CallbackShortcuts(
        bindings: {
          for (final entry in actions.entries)
            if (widget.preferences.binding(entry.key) case final binding?)
              binding.activator: entry.value,
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            extendBody: hasDock && floatingDock,
            bottomNavigationBar: hasDock ? navigationDock(floatingDock) : null,
            body: SafeArea(
              child: Column(
                children: [
                  WindowChrome(running: core.running, busy: busy),
                  Expanded(
                    child: Row(
                      children: [
                        if (!hasDock)
                          AnimatedSize(
                            alignment: AlignmentDirectional.centerStart,
                            duration: motion == TabMotion.none || reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 150),
                            curve: Curves.easeOutCubic,
                            child: Sidebar(
                              compact: compact,
                              connection: connectionButton(compact),
                              section: section,
                              onNavigate: navigate,
                              onCollapse: canExpand
                                  ? () => setState(() => collapsed = !compact)
                                  : null,
                            ),
                          ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              workspaceToolbar(compactConnection: hasDock),
                              if (notice != null)
                                Material(
                                  color: Palette.redWash,
                                  child: Padding(
                                    padding:
                                        const EdgeInsetsDirectional.fromSTEB(
                                          18,
                                          7,
                                          12,
                                          7,
                                        ),
                                    child: Row(
                                      children: [
                                        const Icon(
                                          Icons.info_outline_rounded,
                                          color: Palette.red,
                                          size: 19,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                notice!,
                                                style: const TextStyle(
                                                  color: Palette.red,
                                                ),
                                              ),
                                              if (needsElevation)
                                                TextButton(
                                                  onPressed: busy
                                                      ? null
                                                      : relaunchElevated,
                                                  child: const Text(
                                                    'Запустить от имени администратора',
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Закрыть',
                                          onPressed: () =>
                                              setState(() => notice = null),
                                          icon: const Icon(
                                            Icons.close_rounded,
                                            size: 18,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              Expanded(
                                child: LayoutBuilder(
                                  builder: (context, bounds) {
                                    final inset = bounds.maxWidth < 750
                                        ? 14.0
                                        : 30.0;
                                    Widget scrollPage(Widget page) =>
                                        SingleChildScrollView(
                                          key: PageStorageKey((
                                            section,
                                            toolPage,
                                          )),
                                          padding: EdgeInsets.fromLTRB(
                                            inset,
                                            25,
                                            inset,
                                            30,
                                          ),
                                          child: page,
                                        );
                                    final page = switch (section) {
                                      Section.panel => panel(),
                                      Section.rules => scrollPage(
                                        RulesPage(
                                          presets: routing.rulePresets,
                                          onAdd: () => editPreset(),
                                          onEdit: editPreset,
                                          onRemove: removePreset,
                                        ),
                                      ),
                                      Section.stats => scrollPage(
                                        StatsPage(stats: core.stats),
                                      ),
                                      Section.profiles => scrollPage(
                                        ProfilesPage(
                                          profiles: routing.profiles,
                                          importing: importing,
                                          onAdd: () => importProfile(),
                                          onUpdate: importProfile,
                                          onEdit: (profile) =>
                                              importProfile(profile, true),
                                          onRemove: removeProfile,
                                        ),
                                      ),
                                      Section.tools => scrollPage(
                                        Align(
                                          alignment:
                                              AlignmentDirectional.topStart,
                                          child: ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              minWidth: double.infinity,
                                            ),
                                            child: SettingsPage(
                                              page: toolPage,
                                              onOpen: openTool,
                                              preferences: widget.preferences,
                                              onChange: updatePreferences,
                                              versions: installedVersions,
                                              availableVersions:
                                                  availableVersions,
                                              checking: checkingUpdates,
                                              onUpdate: openUpdate,
                                              geobases: GeobaseSettings(
                                                repository: geobases,
                                                onUpdate: () {
                                                  if (mounted &&
                                                      core.activeRouting?.rules.any(
                                                            (rule) =>
                                                                rule.enabled &&
                                                                rule.kind ==
                                                                    RuleKind
                                                                        .geo,
                                                          ) ==
                                                          true) {
                                                    setState(
                                                      () =>
                                                          dataNeedsApply = true,
                                                    );
                                                  }
                                                },
                                              ),
                                              core: CoreTools(
                                                key: ValueKey((
                                                  configurations.selectedId,
                                                  routing.corePath,
                                                  routing.port,
                                                  routing.networkInterface,
                                                  toolPage,
                                                )),
                                                routing:
                                                    toolPage == ToolPage.general
                                                    ? routing.copyWith(
                                                        options: routing.options
                                                            .withPingFrom(
                                                              widget
                                                                      .preferences
                                                                      .pingOptions ??
                                                                  routing
                                                                      .options,
                                                            ),
                                                      )
                                                    : routing,
                                                section: switch (toolPage) {
                                                  ToolPage.general =>
                                                    CoreSettingsSection.ping,
                                                  ToolPage.dns =>
                                                    CoreSettingsSection.dns,
                                                  _ =>
                                                    CoreSettingsSection
                                                        .connection,
                                                },
                                                onOpenDns: () =>
                                                    openTool(ToolPage.dns),
                                                onSave:
                                                    toolPage == ToolPage.general
                                                    ? (
                                                        next,
                                                      ) => updatePreferences(
                                                        widget.preferences.copyWith(
                                                          pingOptions:
                                                              const CoreOptions()
                                                                  .withPingFrom(
                                                                    next.options,
                                                                  ),
                                                        ),
                                                      )
                                                    : save,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    };
                                    return AnimatedSwitcher(
                                      duration: switch (motion) {
                                        TabMotion.none => Duration.zero,
                                        _ => Duration(
                                          milliseconds: reduceMotion ? 90 : 150,
                                        ),
                                      },
                                      transitionBuilder: (child, animation) =>
                                          switch (motion) {
                                            TabMotion.slide => SlideTransition(
                                              position: animation.drive(
                                                Tween(
                                                  begin: const Offset(.035, 0),
                                                  end: Offset.zero,
                                                ),
                                              ),
                                              textDirection: Directionality.of(
                                                context,
                                              ),
                                              child: FadeTransition(
                                                opacity: animation,
                                                child: child,
                                              ),
                                            ),
                                            _ => FadeTransition(
                                              opacity: animation,
                                              child: child,
                                            ),
                                          },
                                      switchInCurve: Curves.easeOut,
                                      switchOutCurve: Curves.easeIn,
                                      layoutBuilder: (current, previous) =>
                                          Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              for (final outgoing in previous)
                                                IgnorePointer(
                                                  child: ExcludeSemantics(
                                                    child: outgoing,
                                                  ),
                                                ),
                                              ?current,
                                            ],
                                          ),
                                      child: KeyedSubtree(
                                        key: ValueKey((
                                          section,
                                          section == Section.tools
                                              ? toolPage
                                              : null,
                                        )),
                                        child: ExcludeFocus(
                                          excluding: switching,
                                          child: IgnorePointer(
                                            ignoring: switching,
                                            child: page,
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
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
          ),
        ),
      );
    },
  );

  Widget navigationDock(bool floating) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final motion =
        MediaQuery.disableAnimationsOf(context) ||
            widget.preferences.tabMotion == TabMotion.none
        ? Duration.zero
        : const Duration(milliseconds: 150);
    final innerRadius = BorderRadius.circular(floating ? 25 : 16);
    final labelHeight = MediaQuery.textScalerOf(context).scale(10);
    return SafeArea(
      top: false,
      minimum: floating
          ? const EdgeInsets.fromLTRB(12, 0, 12, 11)
          : EdgeInsets.zero,
      child: LiquidGlassLens(
        role: GlassRole.dock,
        radius: floating ? 30 : 0,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: SizedBox(
            height: 36 + labelHeight * 2.2,
            child: Stack(
              fit: StackFit.expand,
              children: [
                IgnorePointer(
                  child: AnimatedAlign(
                    alignment: AlignmentDirectional(
                      -1 + 2 * section.index / (Section.values.length - 1),
                      0,
                    ),
                    duration: motion,
                    curve: Curves.easeOutCubic,
                    child: FractionallySizedBox(
                      widthFactor: 1 / Section.values.length,
                      heightFactor: 1,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.onSurface.withValues(alpha: .10),
                          borderRadius: innerRadius,
                        ),
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (final item in Section.values)
                      Expanded(
                        child: Tooltip(
                          message: item.localized(context),
                          excludeFromSemantics: true,
                          child: Semantics(
                            selected: item == section,
                            button: true,
                            label: item.localized(context),
                            excludeSemantics: true,
                            onTap: () => navigate(item),
                            child: Material(
                              type: MaterialType.transparency,
                              child: InkWell(
                                mouseCursor: SystemMouseCursors.click,
                                borderRadius: innerRadius,
                                onTap: () => navigate(item),
                                child: Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        item.icon,
                                        size: 20,
                                        color: item == section
                                            ? colors.primary
                                            : colors.onSurface,
                                      ),
                                      const SizedBox(height: 3),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 3,
                                        ),
                                        child: Text(
                                          switch (item) {
                                            Section.rules => uiText(
                                              context,
                                              'Правила',
                                              'Rules',
                                            ),
                                            Section.tools => uiText(
                                              context,
                                              'Ещё',
                                              'More',
                                            ),
                                            _ => item.localized(context),
                                          },
                                          textAlign: TextAlign.center,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                fontSize: 10,
                                                height: 1.1,
                                                color: item == section
                                                    ? colors.primary
                                                    : colors.onSurfaceVariant,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget workspaceToolbar({required bool compactConnection}) => GlassSurface(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    radius: 0,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final compact =
              bounds.maxWidth < 460 ||
              MediaQuery.textScalerOf(context).scale(14) > 19;
          final Widget? apply = core.running && dirty && !busy
              ? compact
                    ? IconButton.outlined(
                        tooltip: 'Применить схему',
                        onPressed: () => toggleCore(apply: true),
                        icon: const Icon(Icons.sync_rounded),
                      )
                    : OutlinedButton.icon(
                        onPressed: () => toggleCore(apply: true),
                        icon: const Icon(Icons.sync_rounded),
                        label: const Text('Применить схему'),
                      )
              : null;
          return Row(
            children: [
              if (compactConnection) ...[
                connectionButton(true),
                if (apply != null) ...[const SizedBox(width: 8), apply],
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Align(
                  alignment: compactConnection
                      ? AlignmentDirectional.centerEnd
                      : AlignmentDirectional.centerStart,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 304),
                    child: SizedBox(
                      height: compactConnection ? 44 : null,
                      width: double.infinity,
                      child: ConfigurationMenu(
                        configurations: configurations,
                        enabled: canSwitch,
                        compact: compactConnection,
                        onSelect: (id) =>
                            changeConfiguration((state) => state.select(id)),
                        onAction: editConfiguration,
                      ),
                    ),
                  ),
                ),
              ),
              if (!compactConnection && apply != null) ...[
                const SizedBox(width: 14),
                apply,
              ],
            ],
          );
        },
      ),
    ),
  );

  Widget connectionButton(bool compact) {
    final label = core.running
        ? uiText(context, 'Отключить', 'Disconnect')
        : uiText(context, 'Подключить', 'Connect');
    final icon = busy
        ? const SizedBox.square(
            dimension: 17,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(
            core.running
                ? Icons.stop_rounded
                : Icons.power_settings_new_rounded,
            size: 19,
          );
    final connectionStyle = FilledButton.styleFrom(
      backgroundColor: core.running ? Palette.green : Palette.red,
      foregroundColor: Palette.onAccent,
    );
    final onPressed = busy ? null : () => toggleCore();
    return SizedBox(
      height: 44,
      width: compact ? 44 : null,
      child: compact
          ? IconButton.filled(
              tooltip: label,
              onPressed: onPressed,
              style: IconButton.styleFrom(
                backgroundColor: core.running ? Palette.green : Palette.red,
                foregroundColor: Palette.onAccent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                padding: EdgeInsets.zero,
              ),
              icon: icon,
            )
          : FilledButton.icon(
              onPressed: onPressed,
              style: connectionStyle,
              icon: icon,
              label: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
            ),
    );
  }

  Widget panel() => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(14, 11, 14, 14),
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        color: Theme.of(context).colorScheme.surface,
      ),
      child: Padding(
        padding: const EdgeInsets.all(1),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              graphToolbar(),
              Expanded(
                child: RouteGraph(
                  key: ValueKey(configurations.selectedId),
                  camera: _graphCameras.putIfAbsent(
                    configurations.selectedId,
                    RouteGraphCamera.new,
                  ),
                  routing: routing,
                  canvasPattern: widget.preferences.canvasPattern,
                  onConnect: connect,
                  onEdit: editRule,
                  onMoveRule: busy ? null : moveRule,
                  onRemove: removeOutput,
                  onInputs: () => openTool(ToolPage.core),
                  onAddInbound: busy ? null : editInbound,
                  onAddRule: busy ? null : addRule,
                  onAddOutput: busy ? null : addOutput,
                  onEditInbound: editInbound,
                  onRemoveInbound: removeInbound,
                  onTunToggle: busy || (!Platform.isWindows && !routing.tun)
                      ? null
                      : () => toggleInput(tun: true),
                  onSystemProxyToggle:
                      busy || (!Platform.isWindows && !routing.systemProxy)
                      ? null
                      : () => toggleInput(tun: false),
                  onDnsSettings: editDns,
                  onPing: ping,
                  delays: delays,
                  pinging: pinging,
                  ruleIcons: {
                    for (final item in catalog?.items ?? const <ReadyRule>[])
                      item.id: ?item.icon,
                    for (final item in localRules) item.id: ?item.icon,
                    for (final entry in detectedApps.entries)
                      'process:${entry.key}': ?entry.value.icon,
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget graphToolbar() => GlassSurface(
    color: Theme.of(context).colorScheme.surfaceContainer,
    radius: 0,
    child: Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 2, 8, 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              uiText(context, 'Схема маршрутов', 'Routing graph'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
          ),
          IconButton(
            tooltip: uiText(
              context,
              'Проверка внешнего IP и утечек',
              'IP and DNS leak check',
            ),
            onPressed: openNetworkCheck,
            icon: const Icon(Icons.radar_rounded, size: 20),
          ),
          IconButton(
            tooltip: 'Быстрый пресет',
            onPressed: canSwitch ? openQuickPreset : null,
            icon: const Icon(Icons.bolt_rounded, size: 20),
          ),
        ],
      ),
    ),
  );
}
