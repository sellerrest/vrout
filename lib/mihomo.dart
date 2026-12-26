import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'core_options.dart';
import 'geobases.dart';
import 'routing.dart';
import 'local_rules.dart';
import 'subscription_device.dart';
import 'subscription_metadata.dart';
import 'telemetry.dart';
import 'windows_network.dart';

final applicationDirectory = File(Platform.resolvedExecutable).parent;
final bundledMihomo = File(
  '${applicationDirectory.path}/${Platform.isWindows ? 'mihomo.exe' : 'mihomo'}',
);
final isPortable =
    Platform.isWindows &&
    File('${applicationDirectory.path}/vrout.portable').existsSync();
final dataPath = _dataPath();

String _dataPath() {
  if (isPortable) return '${applicationDirectory.path}\\userdata';
  final environment = Platform.environment;
  final home = environment['HOME'];
  final base = switch (Platform.operatingSystem) {
    'windows' => environment['LOCALAPPDATA'],
    'linux' => switch (environment['XDG_DATA_HOME']) {
      final path? when path.startsWith('/') => path,
      _ when home != null => '$home/.local/share',
      _ => null,
    },
    _ => null,
  };
  return '${base ?? Directory.systemTemp.path}${Platform.pathSeparator}vrout';
}

class MihomoException implements Exception {
  const MihomoException(this.message, {this.needsElevation = false});
  final String message;
  final bool needsElevation;

  @override
  String toString() => message;
}

class UnsupportedDelayOptions extends MihomoException {
  const UnsupportedDelayOptions()
    : super('Для этой проверки требуется ядро vrout с поддержкой типов пинга.');
}

class CoreLog {
  const CoreLog(this.time, this.line);
  final DateTime time;
  final String line;
}

class Mihomo {
  Mihomo(this.onChange);
  final void Function() onChange;
  final logs = <CoreLog>[];
  final stats = MihomoStats();
  static const _windows = WindowsNetwork();
  static File get _proxyJournal => File('$dataPath/windows-proxy.json');
  static String _providerName(int index) => 'vrout-profile-$index';

  static Future<void> recoverWindowsProxy() => _windows.recover(_proxyJournal);

  static const tunPermission = MihomoException(
    'Для запуска TUN нужны права администратора.',
    needsElevation: true,
  );
  static MihomoException _localPortFailure(int port) => MihomoException(
    'Не удалось открыть локальный порт $port. '
    'Выберите свободный порт в «Инструментах».',
  );
  CoreSession? _session;
  Routing? activeRouting;
  String? version;
  bool get running => _session != null;

  static Future<String?> findCore(String configured) async {
    if (configured.trim().isNotEmpty) {
      final path = configured.trim().replaceAll('"', '');
      final managedPortableCore = RegExp(
        r'^updates/core-\d+\.\d+\.\d+-vrout\.\d+/mihomo\.exe$',
      );
      final file = File(
        isPortable && managedPortableCore.hasMatch(path)
            ? '$dataPath/$path'
            : path,
      );
      return await file.exists() ? file.absolute.path : null;
    }
    if (await bundledMihomo.exists()) return bundledMihomo.absolute.path;
    final name = Platform.isWindows ? 'mihomo.exe' : 'mihomo';
    final directories = [
      Directory.current.path,
      dataPath,
      ...(Platform.environment['PATH'] ?? '').split(
        Platform.isWindows ? ';' : ':',
      ),
    ];
    for (final dir in directories.where((dir) => dir.isNotEmpty)) {
      final file = File(
        '${dir.replaceAll('"', '')}${Platform.pathSeparator}$name',
      );
      if (await file.exists()) return file.absolute.path;
    }
    return null;
  }

  static Future<String> _requireCore(String path) async =>
      await findCore(path) ??
      (throw const MihomoException(
        'Укажите путь к mihomo в разделе «Инструменты».',
      ));

  static Future<Subscription> import({
    required String corePath,
    required String id,
    required String name,
    required String url,
    String userAgent = defaultSubscriptionUserAgent,
    bool sendHwid = false,
  }) async {
    final executable = await _requireCore(corePath);
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty) {
      throw const MihomoException(
        'Введите действительную ссылку HTTP или HTTPS.',
      );
    }
    final effectiveAgent = userAgent.trim().isEmpty
        ? defaultSubscriptionUserAgent
        : userAgent.trim();
    if (effectiveAgent.length > 256 ||
        RegExp(r'[^\x20-\x7e]').hasMatch(effectiveAgent)) {
      throw const MihomoException(
        'User-Agent должен содержать до 256 печатных ASCII-символов.',
      );
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    late String payload;
    late SubscriptionMetadata metadata;
    try {
      final device = sendHwid
          ? await SubscriptionDevice.headers(Directory(dataPath))
          : const <String, String>{};
      final response = await _subscriptionResponse(
        client,
        uri,
        effectiveAgent,
        device,
      );
      bool hasFlag(String name) =>
          response.headers.value(name)?.toLowerCase() == 'true';
      if (hasFlag('x-hwid-limit') || hasFlag('x-hwid-max-devices-reached')) {
        throw const MihomoException('Для подписки достигнут лимит устройств.');
      }
      if (hasFlag('x-hwid-not-supported')) {
        throw MihomoException(
          sendHwid ? 'Сервер подписки не принял HWID.' : 'Сервер требует HWID. Включите «Передавать HWID» в настройках подписки.',
        );
      }
      if (response.statusCode != 200) {
        throw MihomoException('Подписка вернула HTTP ${response.statusCode}.');
      }
      final bytes = <int>[];
      await response
          .timeout(const Duration(seconds: 15))
          .forEach((chunk) {
            if (bytes.length + chunk.length > 4 * 1024 * 1024) {
              throw const MihomoException('Подписка превышает 4 МБ.');
            }
            bytes.addAll(chunk);
          })
          .timeout(const Duration(seconds: 20));
      payload = utf8.decode(bytes);
      metadata = SubscriptionMetadata.parse(
        payload,
        headers: (key) => response.headers[key] ?? const [],
      );
    } on MihomoException {
      rethrow;
    } catch (_) {
      throw const MihomoException(
        'Не удалось получить подписку. Проверьте ссылку и сеть.',
      );
    } finally {
      client.close(force: true);
    }

    CoreSession? session;
    final work = await Directory.systemTemp.createTemp('vrout-import-');
    try {
      await File('${work.path}/subscription.txt')
          .writeAsString(_normalizeXhttp(payload));
      session = await CoreSession.open(executable, work, {
        'proxy-providers': {
          'subscription': {'type': 'file', 'path': './subscription.txt'},
        },
        'proxy-groups': [
          {
            'name': 'vrout-preview',
            'type': 'select',
            'use': ['subscription'],
            'empty-fallback': 'REJECT',
          },
        ],
        'rules': ['MATCH,REJECT'],
      });
      final provider = await session.get('/providers/proxies/subscription');
      final nodes = <String, VpnNode>{};
      for (final item in provider['proxies'] as List? ?? []) {
        final label = item['name'] as String;
        nodes[label] = VpnNode(label, item['type'] as String);
      }
      if (nodes.isEmpty) throw const FormatException();
      return Subscription(
        id,
        name,
        url,
        payload,
        nodes.values.toList(),
        userAgent: effectiveAgent,
        sendHwid: sendHwid,
        metadata: metadata,
      );
    } catch (_) {
      throw const MihomoException(
        'Mihomo не нашёл серверов в подписке. Проверьте, что ссылка отдаёт Clash YAML, URI или Base64.',
      );
    } finally {
      await session?.close();
      await work.delete(recursive: true);
    }
  }

  static Future<HttpClientResponse> _subscriptionResponse(
    HttpClient client,
    Uri origin,
    String userAgent,
    Map<String, String> device,
  ) async {
    var uri = origin;
    for (var redirects = 0; redirects <= 5; redirects++) {
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 10));
      request.followRedirects = false;
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      if (uri.origin == origin.origin) {
        device.forEach(request.headers.set);
      }
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      if (![301, 302, 303, 307, 308].contains(response.statusCode)) {
        return response;
      }
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (location == null) break;
      final next = uri.resolve(location);
      if (!['http', 'https'].contains(next.scheme) || next.host.isEmpty) break;
      await response.drain<void>().timeout(const Duration(seconds: 10));
      uri = next;
    }
    throw const MihomoException(
      'Не удалось обработать перенаправление подписки.',
    );
  }

  static String _normalizeXhttp(String payload) {
    final content = SubscriptionMetadata.proxyPayload(payload);
    var changed = false;
    final lines = const LineSplitter().convert(content).map((line) {
      if (!line.trimLeft().toLowerCase().startsWith('vless://')) return line;
      final uri = Uri.tryParse(line.trim());
      if (uri == null ||
          uri.queryParameters['type']?.toLowerCase() != 'splithttp') {
        return line;
      }
      changed = true;
      return uri
          .replace(
            queryParameters: {...uri.queryParametersAll, 'type': 'xhttp'},
          )
          .toString();
    });
    final normalized = lines.join('\n');
    return changed ? normalized : content;
  }

  Future<void> checkInboundPort(ProxyInbound inbound) async {
    final address = InternetAddress.tryParse(inbound.address);
    if (address == null) throw const MihomoException('Укажите IPv4 или IPv6.');
    final active = activeRouting;
    final occupied = active?.inbounds
        .where((item) => item.port == inbound.port)
        .firstOrNull;
    final ownMixedPort = active?.port == inbound.port;
    ServerSocket? tcp;
    RawDatagramSocket? udp;
    try {
      if (occupied == null && !ownMixedPort) {
        tcp = await ServerSocket.bind(address, inbound.port);
      }
      if (inbound.protocol == InboundProtocol.socks &&
          occupied?.protocol != InboundProtocol.socks &&
          !ownMixedPort) {
        udp = await RawDatagramSocket.bind(
          address,
          inbound.port,
          reuseAddress: false,
        );
      }
    } on SocketException {
      throw MihomoException(
        'Порт ${inbound.port} занят или адрес ${inbound.address} недоступен.',
      );
    } finally {
      udp?.close();
      await tcp?.close();
    }
  }

  Future<void> start(Routing routing) async {
    if (!Platform.isWindows && (routing.tun || routing.systemProxy)) {
      throw const MihomoException(
        'В этой сборке доступен локальный HTTP/SOCKS5-прокси. Отключите TUN и системный прокси в конфигурации.',
      );
    }
    if (routing.tun && !await WindowsNetwork.elevated()) throw tunPermission;
    final executable = await _requireCore(routing.corePath);
    if (routing.tun) {
      try {
        final available = await ServerSocket.bind(
          InternetAddress.loopbackIPv4,
          routing.port,
        );
        await available.close();
      } on SocketException {
        throw _localPortFailure(routing.port);
      }
    }
    final work = await Directory.systemTemp.createTemp('vrout-session-');
    try {
      final configuration = await writeConfig(routing, work);
      for (final inbound in routing.inbounds) {
        await checkInboundPort(inbound);
      }
      logs.clear();
      final session = await CoreSession.open(
        executable,
        work,
        configuration,
        onLine: (line) {
          logs.insert(0, CoreLog(DateTime.now(), line));
          if (logs.length > 300) logs.removeLast();
        },
      );
      try {
        final info = await session.get('/version');
        if (routing.systemProxy) {
          try {
            await _windows.enable(_proxyJournal, routing.port);
          } catch (_) {
            throw const MihomoException(
              'Не удалось включить системный прокси Windows.',
            );
          }
        }
        version = info['version'] as String?;
      } catch (_) {
        await session.close();
        rethrow;
      }
      _session = session;
      activeRouting = routing;
      stats.attach(session.port, session.secret);
      onChange();
      unawaited(
        session.process.exitCode.then((_) async {
          if (_session != session) return;
          _session = null;
          activeRouting = null;
          version = null;
          stats.detach();
          if (routing.systemProxy) {
            try {
              await _windows.disable(_proxyJournal);
            } catch (_) {
              logs.insert(
                0,
                CoreLog(
                  DateTime.now(),
                  'Не удалось восстановить настройки прокси Windows.',
                ),
              );
            }
          }
          onChange();
          if (await work.exists()) await work.delete(recursive: true);
        }),
      );
    } catch (_) {
      if (await work.exists()) await work.delete(recursive: true);
      rethrow;
    }
  }

  Future<void> replace(Routing next) async {
    if (next.tun && !await WindowsNetwork.elevated()) throw tunPermission;
    final previous = activeRouting;
    final check = await Directory.systemTemp.createTemp('vrout-check-');
    try {
      await writeConfig(next, check);
      await _requireCore(next.corePath);
      for (final inbound in next.inbounds) {
        await checkInboundPort(inbound);
      }
    } finally {
      await check.delete(recursive: true);
    }
    await stop();
    try {
      await start(next);
    } catch (error) {
      if (previous != null) {
        try {
          await start(previous);
        } catch (_) {
          throw const MihomoException(
            'Не удалось применить настройки и восстановить подключение.',
          );
        }
      }
      rethrow;
    }
  }

  Future<int> measureDelay(
    Routing routing,
    RouteTarget target, {
    Uri? url,
  }) async {
    final options = routing.options;
    final probe = url ?? CoreOptions.parseTestUrl(options.testUrl)!;
    if (options.pingMethod == PingMethod.icmp) {
      return _measureIcmp(probe.host, options.timeout);
    }
    try {
      return await _measureThroughCore(routing, target, probe);
    } on UnsupportedDelayOptions {
      final bundled = bundledMihomo;
      final selected = await findCore(routing.corePath);
      if (!await bundled.exists() ||
          selected?.replaceAll('\\', '/').toLowerCase() ==
              bundled.path.replaceAll('\\', '/').toLowerCase()) {
        rethrow;
      }
      return _measureThroughCore(
        routing.copyWith(corePath: bundled.path),
        target,
        probe,
      );
    }
  }

  Future<int> _measureThroughCore(
    Routing routing,
    RouteTarget target,
    Uri probe,
  ) async {
    final options = routing.options;
    final index = routing.profiles.indexWhere((p) => p.id == target.profile);
    final active = activeRouting;
    final runningSession = _session;
    if (runningSession != null &&
        active != null &&
        active.corePath == routing.corePath &&
        active.networkInterface == routing.networkInterface) {
      if (!target.isVpn) {
        return runningSession.measureDelay(target, options, probe);
      }
      final activeIndex = active.profiles.indexWhere(
        (p) => p.id == target.profile,
      );
      if (index >= 0 &&
          activeIndex >= 0 &&
          routing.profiles[index].payload ==
              active.profiles[activeIndex].payload &&
          runningSession.providers.contains(_providerName(activeIndex))) {
        return runningSession.measureDelay(
          target,
          options,
          probe,
          providerIndex: activeIndex,
        );
      }
    }
    final executable = await _requireCore(routing.corePath);
    final work = await Directory.systemTemp.createTemp('vrout-delay-');
    CoreSession? session;
    try {
      final config = await writeConfig(
        routing.copyWith(rules: [], fallback: target, tun: false),
        work,
      );
      config
        ..remove('mixed-port')
        ..remove('listeners');
      (config['dns'] as Map).remove('listen');
      session = await CoreSession.open(executable, work, config);
      return await session.measureDelay(
        target,
        options,
        probe,
        providerIndex: index,
      );
    } finally {
      await session?.close();
      await work.delete(recursive: true);
    }
  }

  static Future<int> _measureIcmp(String host, int timeout) async {
    if (!Platform.isWindows) {
      throw const MihomoException('ICMP доступен в версии для Windows.');
    }
    if (host.startsWith('-') || host.startsWith('/')) {
      throw const MihomoException('Укажите корректный адрес для ICMP.');
    }
    final process = await Process.start('ping.exe', [
      '-n',
      '1',
      '-w',
      '$timeout',
      host,
    ]);
    unawaited(process.stderr.drain<void>());
    final output = process.stdout.transform(latin1.decoder).join();
    final int code;
    try {
      code = await process.exitCode.timeout(
        Duration(milliseconds: timeout + 1000),
      );
    } on TimeoutException {
      process.kill();
      throw const MihomoException('Нет ответа ICMP.');
    }
    final time = RegExp(
      r'[=<] *(\d+) *[^\s,]+(?: +TTL=\d+)? *\r?$',
      caseSensitive: false,
      multiLine: true,
    ).firstMatch(await output);
    if (code != 0 || time == null) {
      throw const MihomoException('Нет ответа ICMP.');
    }
    return max(1, int.parse(time[1]!));
  }

  static Future<Map<String, dynamic>> writeConfig(
    Routing routing,
    Directory work, {
    GeoRepository? geobases,
  }) async {
    final ports = {routing.port};
    for (final inbound in routing.inbounds) {
      if (inbound.port < 1 || inbound.port > 65535) {
        throw MihomoException(
          'У входа «${inbound.name}» указан неверный порт.',
        );
      }
      if (!ports.add(inbound.port)) {
        throw MihomoException(
          'Порт ${inbound.port} уже назначен другому входу.',
        );
      }
      if (InternetAddress.tryParse(inbound.address) == null) {
        throw MihomoException(
          'У входа «${inbound.name}» указан неверный IP-адрес.',
        );
      }
      if (inbound.requiresAuth &&
          (inbound.username.isEmpty || inbound.password.isEmpty)) {
        throw MihomoException(
          'Укажите логин и пароль для входа «${inbound.name}».',
        );
      }
      if (inbound.protocol == InboundProtocol.http &&
          inbound.username.contains(':')) {
        throw const MihomoException(
          'Логин HTTP-прокси должен быть без двоеточия.',
        );
      }
      if (inbound.protocol == InboundProtocol.socks &&
          (utf8.encode(inbound.username).length > 255 ||
              utf8.encode(inbound.password).length > 255)) {
        throw const MihomoException(
          'Логин и пароль SOCKS5 должны занимать до 255 байт каждый.',
        );
      }
    }
    final groups = <Map<String, dynamic>>[];
    final providers = <String, dynamic>{};
    final destinations = <String, String>{};
    final dns = routing.dns;
    final dnsTarget = routing.effectiveDnsTarget;
    final dnsViaVpn = dnsTarget.isVpn;
    final dnsBlocked = dnsTarget.kind == RouteTarget.block.kind;
    final fakeIp = routing.usesFakeDns;
    // Match known destination addresses without resolving unrelated domains.
    final rules = <String>[];
    const localRules = <String>[
      'IP-CIDR,127.0.0.0/8,DIRECT,no-resolve',
      'IP-CIDR,10.0.0.0/8,DIRECT,no-resolve',
      'IP-CIDR,172.16.0.0/12,DIRECT,no-resolve',
      'IP-CIDR,192.168.0.0/16,DIRECT,no-resolve',
      'IP-CIDR,169.254.0.0/16,DIRECT,no-resolve',
      'IP-CIDR6,::1/128,DIRECT,no-resolve',
      'IP-CIDR6,fc00::/7,DIRECT,no-resolve',
      'IP-CIDR6,fe80::/10,DIRECT,no-resolve',
    ];
    if (routing.options.bypassLocal && !dnsViaVpn) {
      rules.addAll(localRules);
    }
    Future<String> outbound(RouteTarget target) async {
      if (!target.isAssigned) {
        throw const MihomoException(
          'Соедините правило с назначением на схеме.',
        );
      }
      if (!target.isVpn) return target.kind;
      if (!routing.available(target)) {
        throw MihomoException(
          'Сервер «${target.node}» недоступен. Выберите другой в конструкторе.',
        );
      }
      if (destinations.containsKey(target.key)) {
        return destinations[target.key]!;
      }
      final index = routing.profiles.indexWhere(
        (profile) => profile.id == target.profile,
      );
      final provider = _providerName(index);
      if (!providers.containsKey(provider)) {
        await File('${work.path}/$provider.txt')
            .writeAsString(_normalizeXhttp(routing.profiles[index].payload));
        providers[provider] = {'type': 'file', 'path': './$provider.txt'};
      }
      final group = 'vrout-out-${groups.length + 1}';
      final nodePattern = RegExp.escape(target.node)
          .replaceAll(String.fromCharCode(96), r'\x60');
      groups.add({
        'name': group,
        'type': 'select',
        'use': [provider],
        'filter': '^$nodePattern\$',
        'empty-fallback': 'REJECT',
      });
      return destinations[target.key] = group;
    }

    void addCondition(RuleCondition condition, String destination, bool vpn) {
      final fromIp =
          condition.kind == RuleKind.network ||
          condition.kind == RuleKind.network6;
      final match = '${condition.kind.code},${condition.value}';
      final options = fromIp && !fakeIp ? ',no-resolve' : '';
      rules.add('$match,$destination$options');
      // Mihomo skips a matching proxy rule when its outbound cannot handle UDP.
      if (vpn) rules.add('$match,REJECT$options');
    }

    final dnsOutbound = await outbound(dnsTarget);
    addCondition(
      (kind: RuleKind.dns, value: '53'),
      dnsOutbound,
      dnsTarget.isVpn,
    );
    if (routing.options.bypassLocal && dnsViaVpn) {
      rules.addAll(localRules);
    }
    List<String> dnsEndpoints(List<String> entries) => [
      for (final entry in entries)
        '${DnsSettings.endpoint(entry) ?? (throw MihomoException('Проверьте адрес DNS «$entry».'))}#$dnsOutbound',
    ];
    if (!dnsBlocked && dns.primary.isEmpty) {
      throw const MihomoException('Укажите хотя бы один основной DNS-сервер.');
    }
    final ruleProviders = <String, Object>{};
    final geoRules = routing.rules
        .where((rule) => rule.enabled && rule.kind == RuleKind.geo)
        .map((rule) => rule.value)
        .toSet();
    final Map<String, ({GeoKind kind, String alias})> geo;
    try {
      geo = await (geobases ?? GeoRepository(dataPath)).writeSelected(
        geoRules,
        work,
      );
    } on FormatException catch (error) {
      throw MihomoException(error.message);
    }
    for (final rule in routing.rules.where((rule) => rule.enabled)) {
      if (rule.kind == RuleKind.geo) {
        final item = geo[rule.value]!;
        final destination = await outbound(rule.target);
        final match = '${item.kind.rule},${item.alias}';
        final options = item.kind == GeoKind.geoip && !fakeIp
            ? ',no-resolve'
            : '';
        rules.add('$match,$destination$options');
        if (rule.target.isVpn) rules.add('$match,REJECT$options');
        continue;
      }
      if (rule.kind == RuleKind.ready) {
        final local = LocalRule.isLocal(rule.value);
        if (!rule.target.isAssigned || (!local && rule.entries.isEmpty)) {
          throw MihomoException(
            'В списке «${rule.title}» нет условий или выхода.',
          );
        }
        final destination = await outbound(rule.target);
        void routeProvider(String provider, {bool noResolve = false}) {
          final options = noResolve ? ',no-resolve' : '';
          rules.add('RULE-SET,$provider,$destination$options');
          if (rule.target.isVpn) rules.add('RULE-SET,$provider,REJECT$options');
        }

        if (local) {
          final files = await LocalRule.providers(rule.value, dataPath);
          if (files.isEmpty) {
            throw MihomoException(
              'Список «${rule.title}» отсутствует. Проверьте папку local-rule-packs.',
            );
          }
          for (final source in files) {
            final provider = 'vrout-rules-${ruleProviders.length}';
            final file =
                '$provider.${source.format == 'text' ? 'txt' : 'yaml'}';
            await source.file.copy('${work.path}/$file');
            ruleProviders[provider] = {
              'type': 'file',
              'path': './$file',
              'behavior': source.behavior,
              'format': source.format,
            };
            routeProvider(provider, noResolve: source.behavior == 'ipcidr');
          }
        } else {
          final provider = 'vrout-rules-${ruleProviders.length}';
          ruleProviders[provider] = {
            'type': 'inline',
            'behavior': 'classical',
            'payload': rule.entries,
          };
          routeProvider(provider);
        }
        continue;
      }
      final conditions = <RuleCondition>[];
      if (rule.kind == RuleKind.preset) {
        final preset = routing.rulePreset(rule.value);
        if (preset == null) {
          throw MihomoException(
            'Правило «${rule.title}» удалено. Выберите другое правило в блоке.',
          );
        }
        try {
          conditions.addAll(preset.conditions);
        } on FormatException catch (error) {
          throw MihomoException('${preset.name}. ${error.message}');
        }
      } else {
        final validation = rule.kind.validate(rule.value);
        if (validation != null) {
          throw MihomoException('${rule.title}. $validation');
        }
        conditions.add((kind: rule.kind, value: rule.value.trim()));
      }
      final destination = await outbound(rule.target);
      for (final condition in conditions) {
        addCondition(condition, destination, rule.target.isVpn);
      }
    }
    rules.add('MATCH,${await outbound(routing.fallback)}');
    if (routing.fallback.isVpn) rules.add('MATCH,REJECT');

    return {
      'mode': 'rule',
      if (geo.isNotEmpty) 'geodata-mode': true,
      'find-process-mode': 'always',
      'mixed-port': routing.port,
      'bind-address': '127.0.0.1',
      if (routing.inbounds.isNotEmpty)
        'listeners': [
          for (final inbound in routing.inbounds)
            {
              'name': inbound.coreName,
              'type': inbound.protocol.coreType,
              'listen': inbound.address,
              'port': inbound.port,
              if (inbound.protocol == InboundProtocol.socks) 'udp': true,
              if (inbound.requiresAuth)
                'users': [
                  {'username': inbound.username, 'password': inbound.password},
                ],
            },
        ],
      if (routing.networkInterface.isNotEmpty)
        'interface-name': routing.networkInterface,
      'allow-lan': false,
      'log-level': 'info',
      'unified-delay': true,
      'ipv6': routing.options.ipv6,
      'dns': {
        'enable': true,
        if (dns.listen.isNotEmpty) 'listen': dns.listen,
        'ipv6': dns.ipv6,
        'prefer-h3': dns.preferH3,
        if (dnsViaVpn) ...{'use-hosts': false, 'use-system-hosts': false},
        // A VPN DNS route can return a mapped address after upstream lookup.
        'enhanced-mode': fakeIp ? 'fake-ip' : 'redir-host',
        if (fakeIp) 'fake-ip-lookup': true,
        'fake-ip-filter': dns.fakeIpFilter,
        'fake-ip-filter-mode': dns.fakeIpFilterMode.name,
        if (routing.tun) 'fake-ip-range': '198.19.0.1/16',
        'default-nameserver': dns.bootstrap,
        'nameserver': dnsBlocked
            ? ['rcode://refused']
            : dnsEndpoints(dns.primary),
        if (!dnsBlocked && dns.fallback.isNotEmpty) ...{
          'fallback': dnsEndpoints(dns.fallback),
          'fallback-lazy-query': true,
          'fallback-filter': {'geoip': false},
        },
        'proxy-server-nameserver': dns.proxyServers,
        if (dnsTarget.kind == RouteTarget.direct.kind &&
            dns.directServers.isNotEmpty)
          'direct-nameserver': dns.directServers,
      },
      if (routing.tun) ...{
        'tun': {
          'enable': true,
          'device': 'vrout',
          'stack': routing.options.tunStack.name,
          'auto-route': true,
          'auto-detect-interface': routing.networkInterface.isEmpty,
          'strict-route': true,
          'dns-mode': 'hijack',
          'dns-hijack': ['any:53', 'tcp://any:53'],
        },
      },
      'proxy-providers': providers,
      'proxy-groups': groups,
      if (ruleProviders.isNotEmpty) 'rule-providers': ruleProviders,
      'rules': rules,
    };
  }

  Future<void> stop() async {
    final session = _session;
    final restoreProxy = activeRouting?.systemProxy == true;
    _session = null;
    activeRouting = null;
    version = null;
    if (session == null) return;
    stats.detach();
    try {
      if (restoreProxy) await _windows.disable(_proxyJournal);
    } finally {
      await session.close();
      if (await session.work.exists()) {
        await session.work.delete(recursive: true);
      }
      onChange();
    }
  }
}

class CoreSession {
  CoreSession(
    this.process,
    this.work,
    this.port,
    this.secret,
    this.tun,
    this.providers,
  );
  final Process process;
  final Directory work;
  final int port;
  final String secret;
  final bool tun;
  final Set<String> providers;

  static Future<CoreSession> open(
    String executable,
    Directory work,
    Map<String, dynamic> config, {
    void Function(String)? onLine,
  }) async {
    final mixedPort = config['mixed-port'] as int? ?? 0;
    final listeners = {
      for (final inbound in config['listeners'] as List? ?? const [])
        if ((inbound['name'] as String).startsWith('vrout-in-'))
          inbound['name'] as String: inbound['port'] as int,
    };
    int port;
    do {
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      port = socket.port;
      await socket.close();
    } while (port == mixedPort || listeners.containsValue(port));
    final random = Random.secure();
    final secret = base64UrlEncode(
      List.generate(32, (_) => random.nextInt(256)),
    );
    final file = File('${work.path}/config.yaml');
    // A JSON document is accepted as a YAML configuration by mihomo.
    await file.writeAsString(
      jsonEncode({
        ...config,
        'external-controller': '127.0.0.1:$port',
        'secret': secret,
      }),
    );
    final process = await Process.start(executable, [
      '-d',
      work.path,
      '-f',
      file.path,
    ], workingDirectory: work.path);
    final session = CoreSession(
      process,
      work,
      port,
      secret,
      config['tun']?['enable'] == true,
      (config['proxy-providers'] as Map<String, dynamic>?)?.keys.toSet() ?? {},
    );
    final errors = <String>[];
    final pendingListeners = {...listeners};
    final tun = session.tun;
    MihomoException? startupError() {
      for (final line in errors.reversed) {
        if (line.contains('Start TUN listening error:')) {
          if (line.toLowerCase().contains('access is denied')) {
            return Mihomo.tunPermission;
          }
          return MihomoException(
            'Не удалось запустить адаптер TUN. '
            '${line.split('Start TUN listening error: ').last}',
          );
        }
        if (line.contains('Start Mixed(http+socks) server error:')) {
          return Mihomo._localPortFailure(mixedPort);
        }
        for (final entry in pendingListeners.entries) {
          if (line.contains('Listener ${entry.key} listen err:')) {
            return MihomoException(
              'Mihomo не открыл вход на порту ${entry.value}.',
            );
          }
        }
      }
      return null;
    }

    void record(String line) {
      if (errors.length >= 50) errors.removeAt(0);
      errors.add(line);
      if (line.contains('proxy listening at:')) {
        pendingListeners.removeWhere(
          (name, _) => line.contains('[$name] proxy listening at:'),
        );
      }
      onLine?.call(line);
    }

    for (final stream in [process.stdout, process.stderr]) {
      stream
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen(record);
    }
    var exited = false;
    unawaited(process.exitCode.then((_) => exited = true));
    try {
      final clock = Stopwatch()..start();
      final timeout = Duration(seconds: tun ? 25 : 8);
      var apiReady = false;
      var portReady = mixedPort == 0;
      while (!exited && clock.elapsed < timeout) {
        try {
          await session.get('/version');
          apiReady = true;
          final failure = startupError();
          if (failure != null) throw failure;
          if (!tun && mixedPort == 0 && pendingListeners.isEmpty) {
            return session;
          }
          final current = await session.get('/configs');
          portReady = mixedPort == 0 || current['mixed-port'] == mixedPort;
          if (portReady &&
              pendingListeners.isEmpty &&
              (!tun || current['tun']?['enable'] == true)) {
            return session;
          }
        } on SocketException {
          // The controller may bind before Windows finishes creating the adapter.
        } on TimeoutException {
          // The controller may wait for the network listeners to initialize.
        }
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
      final failure = startupError();
      if (failure != null) throw failure;
      if (pendingListeners.isNotEmpty && apiReady) {
        throw MihomoException(
          'Mihomo не открыл вход на порту ${pendingListeners.values.first}.',
        );
      }
      if (apiReady && !exited) {
        throw MihomoException(
          !portReady
              ? 'Mihomo не открыл локальный порт $mixedPort.'
              : 'Windows не успела запустить адаптер TUN.',
        );
      }
      throw MihomoException(
        errors.isEmpty ? 'Mihomo не запустился.' : errors.last,
      );
    } catch (_) {
      await session.close();
      rethrow;
    }
  }

  Future<Map<String, dynamic>> get(
    String path, {
    Duration timeout = const Duration(seconds: 2),
  }) async =>
      jsonDecode(await _request('GET', path, timeout: timeout))
          as Map<String, dynamic>;

  Future<int> measureDelay(
    RouteTarget target,
    CoreOptions options,
    Uri url, {
    int providerIndex = -1,
  }) async {
    final timeout = Duration(milliseconds: options.timeout);
    final path = Uri(
      pathSegments: [
        '',
        if (target.isVpn) ...[
          'providers',
          'proxies',
          Mihomo._providerName(providerIndex),
          target.node,
          'healthcheck',
        ] else ...[
          'proxies',
          target.kind,
          'delay',
        ],
      ],
      queryParameters: {
        'url': url.toString(),
        'timeout': '${timeout.inMilliseconds}',
        'method': options.pingMethod.name.toUpperCase(),
        'keepalive': '${options.keepAlive}',
      },
    );
    final sample = jsonDecode(
      await _request(
        'GET',
        path.toString(),
        timeout: timeout + const Duration(seconds: 2),
        requireDelayOptions:
            options.pingMethod != PingMethod.head ||
            !options.keepAlive ||
            options.timeout > 32767,
      ),
    ) as Map<String, dynamic>;
    return (sample['delay'] as num).toInt();
  }

  Future<String> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 2),
    bool requireDelayOptions = false,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 1);
    try {
      final request = await client.open(method, '127.0.0.1', port, path);
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $secret');
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }
      final response = await request.close().timeout(timeout);
      if (requireDelayOptions &&
          response.headers.value('x-vrout-delay-options') != '1') {
        throw const UnsupportedDelayOptions();
      }
      if (response.statusCode != 200 && response.statusCode != 204) {
        throw MihomoException('API mihomo: HTTP ${response.statusCode}.');
      }
      return await response.transform(utf8.decoder).join().timeout(timeout);
    } finally {
      client.close(force: true);
    }
  }

  Future<void> close() async {
    if (tun) {
      try {
        await _request(
          'PATCH',
          '/configs',
          body: {
            'tun': {'enable': false},
          },
        );
      } catch (_) {
        // The core may have already exited during startup.
      }
    }
    process.kill();
    await process.exitCode;
  }
}
