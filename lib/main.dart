import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show AppExitResponse, AppExitType;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';

import 'configuration_menu.dart';
import 'configurations.dart';
import 'editor.dart';
import 'github_updates.dart';
import 'inbound_editor.dart';
import 'local_rules.dart';
import 'graph.dart';
import 'mihomo.dart';
import 'outputs.dart';
import 'pages.dart';
import 'routing.dart';
import 'stats_page.dart';
import 'theme.dart';
import 'windows_network.dart';
import 'window_chrome.dart';
import 'windows_update.dart';
import 'versions.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  const preview = bool.fromEnvironment('VROUT_PREVIEW');
  final standard = File('$dataPath/settings.json');
  final file = preview ? File('$dataPath/settings-preview.json') : standard;
  final source = preview && !await file.exists() ? standard : file;
  var configurations = RoutingConfigurations.initial(Routing.initial());
  String? warning;
  try {
    await Mihomo.recoverWindowsProxy();
  } catch (_) {
    warning = 'Не удалось восстановить предыдущие настройки прокси Windows.';
  }
  if (await source.exists()) {
    try {
      configurations = RoutingConfigurations.fromJson(
        jsonDecode(await source.readAsString()) as Map<String, dynamic>,
        onRemovedOutput: () {
          warning ??= 'Маршруты Zapret перенесены на выход «Блок».';
        },
      );
    } catch (_) {
      warning = 'Не удалось прочитать настройки. Загружены начальные правила.';
    }
  }
  runApp(
    Vrout(
      initial: configurations.selected.routing,
      configurations: configurations,
      settings: file,
      warning: warning,
      connectOnLaunch:
          arguments.contains('--connect-after-update') ||
          (arguments.contains('--connect-tun') &&
              configurations.selected.routing.tun),
    ),
  );
}

class Vrout extends StatelessWidget {
  const Vrout({
    super.key,
    required this.initial,
    this.configurations,
    this.settings,
    this.warning,
    this.connectOnLaunch = false,
  });
  final Routing initial;
  final RoutingConfigurations? configurations;
  final File? settings;
  final String? warning;
  final bool connectOnLaunch;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'vrout',
    debugShowCheckedModeBanner: false,
    theme: vroutTheme(),
    home: Workspace(
      initial: initial,
      configurations: configurations,
      settings: settings,
      warning: warning,
      connectOnLaunch: connectOnLaunch,
    ),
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
  });
  final Routing initial;
  final RoutingConfigurations? configurations;
  final File? settings;
  final String? warning;
  final bool connectOnLaunch;

  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  late RoutingConfigurations configurations =
      widget.configurations ?? RoutingConfigurations.initial(widget.initial);
  Routing get routing => configurations.selected.routing;
  late final Mihomo core = Mihomo(() {
    if (mounted && !closing) setState(() {});
  });
  late final AppLifecycleListener lifecycle;
  late String? notice = widget.warning;
  Section section = Section.panel;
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
  late final updater = WindowsUpdate(github, Directory('$dataPath/updates'));
  late final catalogFile = File('$dataPath/rule-catalog.json');
  final releases = <UpdateComponent, BinaryRelease>{};
  final checkErrors = <UpdateComponent>{};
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

  void navigate(Section target) => setState(() => section = target);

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
        final bundled = File(
          '${File(Platform.resolvedExecutable).parent.path}/mihomo.exe',
        );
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
    for (final component in UpdateComponent.values) checkUpdate(component),
  ]).then<void>((_) {}).whenComplete(() => updateCheck = null);

  Future<void> checkUpdate(UpdateComponent component) async {
    try {
      final release = await github.latestBinary(
        component,
        appInstaller: WindowsUpdate.isInstalled,
      );
      if (mounted) setState(() => releases[component] = release);
      if (mounted) setState(() => checkErrors.remove(component));
    } on Exception {
      if (mounted) setState(() => checkErrors.add(component));
    }
  }

  Future<void> openUpdate(UpdateComponent component) async {
    if (busy || importing || pinging.isNotEmpty) return;
    if (!availableVersions.containsKey(component)) {
      await (updateCheck ?? checkUpdate(component));
    }
    if (!mounted || busy || importing || pinging.isNotEmpty) return;
    final installed = installedVersions[component] ?? '—';
    final available = availableVersions[component];
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(component.label),
        content: Text(
          available == null
              ? (checkErrors.contains(component)
                    ? 'Установлена $installed. Не удалось проверить обновления на GitHub.'
                    : 'Установлена $installed. Обновлений нет.')
              : 'Установлена $installed. Доступна $available.'
                    '${component == UpdateComponent.app ? '\nПриложение перезапустится.' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(available == null ? 'Закрыть' : 'Отмена'),
          ),
          if (available != null)
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Обновить'),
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
          routing.networkInterface != nextRoute.networkInterface) {
        delays.clear();
      }
      configurations = next;
    });
    final file = widget.settings;
    if (file == null) return;
    writes = writes.then((_) async {
      try {
        await file.parent.create(recursive: true);
        final temp = File('${file.path}.tmp');
        await temp.writeAsString(jsonEncode(next), flush: true);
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
      final approved = await showDialog<bool>(
        context: context,
        builder: (dialog) => RuleDialog(
          title: 'Удалить конфигурацию?',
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
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) {
        void submit() {
          if (form.currentState!.validate()) Navigator.pop(dialog, name.trim());
        }

        return RuleDialog(
          title: action.label,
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

  Future<void> addRule() async {
    final choice = await showDialog<Object>(
      context: context,
      builder: (dialog) => FutureBuilder<void>(
        future: initialCatalog,
        builder: (context, load) => RulePicker(
          presets: routing.rulePresets,
          catalog: catalog?.items ?? [],
          local: localRules,
          loading:
              catalog == null && load.connectionState != ConnectionState.done,
          onRules: () {
            Navigator.pop(dialog);
            navigate(Section.rules);
          },
          onDownload: () {
            Navigator.pop(dialog);
            unawaited(openUpdate(UpdateComponent.rules));
          },
        ),
      ),
    );
    if (!mounted || choice == null) return;
    final (title, kind, value, entries) = switch (choice) {
      ReadyRule rule => (rule.name, RuleKind.ready, rule.id, rule.entries),
      LocalRule rule => (rule.name, RuleKind.ready, rule.id, const <String>[]),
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
    final result = await showDialog<ProxyInbound>(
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
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialog) => RuleDialog(
        title: 'Удалить вход?',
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
    final target = await showDialog<RouteTarget>(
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
    setState(() => pinging.add(target.key));
    int? delay;
    try {
      delay = await core.measureDelay(snapshot, target);
    } catch (_) {
      // An unsuccessful check is shown without a fabricated latency.
    }
    if (mounted) {
      setState(() {
        pinging.remove(target.key);
        if (routing.corePath == snapshot.corePath &&
            routing.networkInterface == snapshot.networkInterface) {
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
    final preset = await showDialog<RulePreset>(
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
    final dns = await showDialog<DnsSettings>(
      context: context,
      builder: (_) => DnsEditor(initial: routing.dns),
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
    final remove = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Удалить «${preset.name}»?'),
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
    if (rule != null && rule.kind == RuleKind.ready) {
      final local = LocalRule.isLocal(rule.value);
      final preview = local
          ? LocalRule.preview(rule.value, dataPath)
          : Future.value(rule.entries);
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(rule.title),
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
    final result = await showDialog<RouteRule>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, refresh) => RuleDialog(
          title: rule == null ? 'Новое правило' : 'Редактировать правило',
          icon: Icons.alt_route_rounded,
          content: RuleEditor(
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
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Отмена'),
            ),
          ],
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
        ? await showDialog<SubscriptionDetails>(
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
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Удалить подписку?'),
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
      final compact = !canExpand || (collapsed ?? constraints.maxWidth < 940);
      return Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              WindowChrome(running: core.running, busy: busy),
              Expanded(
                child: Row(
                  children: [
                    Sidebar(
                      compact: compact,
                      connection: connectionButton(compact),
                      section: section,
                      onNavigate: navigate,
                      onCollapse: canExpand
                          ? () => setState(() => collapsed = !compact)
                          : null,
                      running: core.running,
                      versions: installedVersions,
                      newVersions: availableVersions,
                      onUpdate: openUpdate,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          workspaceToolbar(),
                          if (notice != null)
                            Material(
                              color: Palette.redWash,
                              child: Padding(
                                padding: const EdgeInsetsDirectional.fromSTEB(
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
                                      key: PageStorageKey(section),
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
                                    CoreTools(
                                      key: ValueKey((
                                        configurations.selectedId,
                                        routing.corePath,
                                        routing.port,
                                        routing.networkInterface,
                                      )),
                                      routing: routing,
                                      onSave: (next) {
                                        save(next);
                                        message('Настройки ядра сохранены');
                                      },
                                    ),
                                  ),
                                };
                                return AnimatedSwitcher(
                                  duration: Duration(
                                    milliseconds:
                                        MediaQuery.disableAnimationsOf(context)
                                        ? 90
                                        : 150,
                                  ),
                                  switchInCurve: Curves.easeOut,
                                  switchOutCurve: Curves.easeIn,
                                  layoutBuilder: (current, previous) => Stack(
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
                                    key: ValueKey(section),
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
      );
    },
  );

  Widget workspaceToolbar() => DecoratedBox(
    decoration: const BoxDecoration(
      color: Palette.sidebar,
      border: Border(bottom: BorderSide(color: Palette.border)),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final compact =
              bounds.maxWidth < 460 ||
              MediaQuery.textScalerOf(context).scale(14) > 19;
          return Row(
            children: [
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 304),
                    child: ConfigurationMenu(
                      configurations: configurations,
                      enabled: canSwitch,
                      onSelect: (id) =>
                          changeConfiguration((state) => state.select(id)),
                      onAction: editConfiguration,
                    ),
                  ),
                ),
              ),
              if (core.running && dirty && !busy) ...[
                const SizedBox(width: 14),
                if (compact)
                  IconButton.outlined(
                    tooltip: 'Применить схему',
                    onPressed: () => toggleCore(apply: true),
                    icon: const Icon(Icons.sync_rounded),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: () => toggleCore(apply: true),
                    icon: const Icon(Icons.sync_rounded),
                    label: const Text('Применить схему'),
                  ),
              ],
            ],
          );
        },
      ),
    ),
  );

  Widget connectionButton(bool compact) {
    final label = core.running ? 'Отключить' : 'Подключить';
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
      child: compact
          ? IconButton.filled(
              tooltip: label,
              onPressed: onPressed,
              style: connectionStyle,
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
        border: Border.all(color: Palette.border),
        color: Palette.canvas,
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
                  routing: routing,
                  onConnect: connect,
                  onEdit: editRule,
                  onMoveRule: busy ? null : moveRule,
                  onRemove: removeOutput,
                  onInputs: () => navigate(Section.tools),
                  onAddInbound: busy ? null : editInbound,
                  onAddRule: busy ? null : addRule,
                  onAddOutput: busy ? null : addOutput,
                  onEditInbound: editInbound,
                  onRemoveInbound: removeInbound,
                  onTunToggle: busy ? null : () => toggleInput(tun: true),
                  onSystemProxyToggle: busy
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
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget graphToolbar() => const DecoratedBox(
    decoration: BoxDecoration(
      color: Palette.surface,
      border: Border(bottom: BorderSide(color: Palette.border)),
    ),
    child: Padding(
      padding: EdgeInsetsDirectional.fromSTEB(16, 11, 16, 11),
      child: Text(
        'Схема маршрутов',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
      ),
    ),
  );
}
