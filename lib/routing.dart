import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'core_options.dart';
import 'subscription_metadata.dart';

const dnsRuleId = 'dns-queries';

enum RuleKind {
  suffix('Домен и поддомены', 'DOMAIN-SUFFIX', 'example.com'),
  domain('Точный домен', 'DOMAIN', 'api.example.com'),
  keyword('Часть домена', 'DOMAIN-KEYWORD', 'example'),
  network('Сеть IPv4', 'IP-CIDR', '192.168.0.0/16'),
  network6('Сеть IPv6', 'IP-CIDR6', '2001:db8::/32'),
  process('Имя процесса', 'PROCESS-NAME', 'chrome.exe'),
  wildcard('Поддомены', 'DOMAIN-WILDCARD', '*.example.com'),
  preset('Сохранённое правило', '', ''),
  ready('Готовый список', '', ''),
  geo('Геобаза', '', ''),
  dns('DNS-запросы', 'DST-PORT', '');

  const RuleKind(this.label, this.code, this.hint);
  final String label, code, hint;

  String? validate(String input) {
    final value = input.trim();
    if (value.isEmpty || RegExp(r'[,\r\n\x00]').hasMatch(value)) {
      return 'Введите условие без запятых и переносов.';
    }
    if (this == network || this == network6) {
      final parts = value.split('/');
      final max = this == network ? 32 : 128;
      final prefix = parts.length == 2 ? int.tryParse(parts.last) : null;
      final address = InternetAddress.tryParse(parts.first);
      if (prefix == null ||
          prefix < 0 ||
          prefix > max ||
          address?.type !=
              (this == network
                  ? InternetAddressType.IPv4
                  : InternetAddressType.IPv6)) {
        return 'Укажите адрес и длину префикса, например $hint.';
      }
    }
    if ((this == suffix || this == domain || this == keyword) &&
        RegExp(r'[\s/:*]').hasMatch(value)) {
      return 'Введите домен без схемы, пути и звёздочек.';
    }
    return null;
  }
}

typedef RuleCondition = ({RuleKind kind, String value});

class RulePreset {
  const RulePreset(this.id, this.name, this.ips, this.domains, this.processes);

  final String id, name;
  final List<String> ips, domains, processes;

  static List<String> entries(String text) => text
      .split(RegExp(r'[,;\r\n]+'))
      .map((value) => value.trim())
      .where((value) => value.isNotEmpty)
      .toSet()
      .toList();

  static RuleCondition? ipCondition(String input) {
    final parts = input.split('/');
    if (parts.length > 2 || parts.first.contains('%')) return null;
    final address = InternetAddress.tryParse(parts.first);
    if (address == null) return null;
    final ipv4 = address.type == InternetAddressType.IPv4;
    final bits = ipv4 ? 32 : 128;
    final prefix = parts.length == 1 ? bits : int.tryParse(parts[1]);
    if (prefix == null || prefix < 0 || prefix > bits) return null;
    return (
      kind: ipv4 ? RuleKind.network : RuleKind.network6,
      value: '${address.address}/$prefix',
    );
  }

  static RuleCondition? domainCondition(String input) {
    final lower = input.toLowerCase();
    final pattern = lower.endsWith('.')
        ? lower.substring(0, lower.length - 1)
        : lower;
    final subdomains = pattern.startsWith('*.');
    final domain = subdomains ? pattern.substring(2) : pattern;
    if (domain.isEmpty ||
        domain.length > 253 ||
        domain.split('.').any((label) => !_domainLabel.hasMatch(label))) {
      return null;
    }
    if (subdomains && !domain.contains('.')) return null;
    return (
      kind: subdomains
          ? RuleKind.wildcard
          : domain.contains('.')
          ? RuleKind.domain
          : RuleKind.keyword,
      value: pattern,
    );
  }

  static final _domainLabel = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');

  static RuleCondition? processCondition(String input) {
    if (input.isEmpty || RegExp(r'[,;\\/:*?"<>|\x00-\x1f]').hasMatch(input)) {
      return null;
    }
    return (kind: RuleKind.process, value: input);
  }

  List<RuleCondition> get conditions => [
    for (final ip in ips) _require(ipCondition(ip), ip),
    for (final domain in domains) _require(domainCondition(domain), domain),
    for (final process in processes)
      _require(processCondition(process), process),
  ];

  static RuleCondition _require(RuleCondition? condition, String input) =>
      condition ?? (throw FormatException('Некорректное условие «$input».'));

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'ips': ips,
    'domains': domains,
    'processes': processes,
  };

  factory RulePreset.fromJson(Map<String, dynamic> json) => RulePreset(
    json['id'] as String,
    json['name'] as String,
    (json['ips'] as List).cast<String>(),
    (json['domains'] as List).cast<String>(),
    (json['processes'] as List).cast<String>(),
  );
}

class RouteTarget {
  const RouteTarget(this.kind, [this.profile = '', this.node = '']);
  static const direct = RouteTarget('DIRECT');
  static const block = RouteTarget('REJECT');
  static const unassigned = RouteTarget('UNASSIGNED');

  final String kind, profile, node;
  bool get isVpn => kind == 'VPN';
  bool get isAssigned => kind != 'UNASSIGNED';
  String get key => jsonEncode([kind, profile, node]);
  String get label => switch (kind) {
    'VPN' => node,
    'REJECT' => 'Блок',
    'UNASSIGNED' => 'Без маршрута',
    _ => 'Прямой',
  };

  factory RouteTarget.fromKey(String key) {
    final parts = jsonDecode(key) as List;
    return RouteTarget(
      parts[0] as String,
      parts[1] as String,
      parts[2] as String,
    );
  }
}

class RouteRule {
  const RouteRule(
    this.id,
    this.title,
    this.kind,
    this.value,
    this.target, {
    this.enabled = true,
    this.entries = const [],
    this.icon,
  });
  final String id, title, value;
  final RuleKind kind;
  final RouteTarget target;
  final bool enabled;
  final List<String> entries;
  final Uint8List? icon;

  RouteRule withTarget(RouteTarget next, {required bool enabled}) => RouteRule(
    id,
    title,
    kind,
    value,
    next,
    enabled: enabled,
    entries: entries,
    icon: icon,
  );

  RouteRule withEntries(List<String> next) => RouteRule(
    id,
    title,
    kind,
    value,
    target,
    enabled: enabled,
    entries: next,
    icon: icon,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'kind': kind.name,
    'value': value,
    'target': target.key,
    'enabled': enabled,
    if (entries.isNotEmpty) 'entries': entries,
    if (icon case final bytes?) 'icon': base64Encode(bytes),
  };

  factory RouteRule.fromJson(Map<String, dynamic> json) => RouteRule(
    json['id'],
    json['title'],
    RuleKind.values.byName(json['kind']),
    json['value'],
    RouteTarget.fromKey(json['target']),
    enabled: json['enabled'],
    entries: (json['entries'] as List?)?.cast<String>() ?? const [],
    icon: _decodeIcon(json['icon']),
  );

  static Uint8List? _decodeIcon(Object? value) {
    if (value is! String || value.isEmpty || value.length > 65536) return null;
    try {
      return base64Decode(value);
    } on FormatException {
      return null;
    }
  }
}

class VpnNode {
  const VpnNode(this.name, this.type);
  final String name, type;
  Map<String, String> toJson() => {'name': name, 'type': type};
  factory VpnNode.fromJson(Map<String, dynamic> json) =>
      VpnNode(json['name'], json['type']);
}

const defaultSubscriptionUserAgent = 'vrout';
typedef SubscriptionDetails = ({
  String name,
  String url,
  String userAgent,
  bool sendHwid,
});

class Subscription {
  static const defaultName = 'VPN-подписка';

  const Subscription(
    this.id,
    this.name,
    this.url,
    this.payload,
    this.nodes, {
    this.userAgent = defaultSubscriptionUserAgent,
    this.sendHwid = false,
    this.metadata = const SubscriptionMetadata(),
  });
  final String id, name, url, payload;
  final List<VpnNode> nodes;
  final String userAgent;
  final bool sendHwid;
  final SubscriptionMetadata metadata;
  String get customName => name == defaultName ? '' : name;
  String get displayName =>
      customName.isNotEmpty ? customName : metadata.title ?? defaultName;
  SubscriptionDetails get details =>
      (name: name, url: url, userAgent: userAgent, sendHwid: sendHwid);
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'payload': payload,
    'nodes': nodes,
    'userAgent': userAgent,
    'sendHwid': sendHwid,
    'metadata': metadata.toJson(),
  };
  factory Subscription.fromJson(Map<String, dynamic> json) => Subscription(
    json['id'],
    json['name'],
    json['url'],
    json['payload'],
    (json['nodes'] as List).map((e) => VpnNode.fromJson(e)).toList(),
    userAgent: json['userAgent'] as String? ?? defaultSubscriptionUserAgent,
    sendHwid: json['sendHwid'] as bool? ?? false,
    metadata: switch (json['metadata']) {
      final Map<String, dynamic> saved => SubscriptionMetadata.fromJson(saved),
      _ => SubscriptionMetadata.parse(json['payload'] as String),
    },
  );
}

class DnsSettings {
  const DnsSettings({
    this.target = RouteTarget.direct,
    this.primary = defaultPrimary,
    this.fallback = defaultFallback,
    this.listen = '',
    this.ipv6 = false,
    this.preferH3 = false,
    this.mode = DnsMode.fakeIp,
    this.fakeIpFilter = defaultFakeIpFilter,
    this.fakeIpFilterMode = FakeIpFilterMode.blacklist,
    this.bootstrap = defaultBootstrap,
    this.proxyServers = const ['system'],
    this.directServers = const [],
  });

  static const defaultPrimary = [
    'https://1.1.1.1/dns-query',
    'https://8.8.8.8/dns-query',
    'tls://1.1.1.1:853',
    'tls://8.8.8.8:853',
  ];
  static const defaultFallback = ['77.88.8.8', '9.9.9.9'];
  static const defaultBootstrap = [
    '114.114.114.114',
    '223.5.5.5',
    '8.8.8.8',
    '1.0.0.1',
  ];
  static const defaultFakeIpFilter = [
    'dns.msftnsci.com',
    'www.msftnsci.com',
    'www.msftconnecttest.com',
  ];

  final RouteTarget target;
  final List<String> primary, fallback;
  final String listen;
  final bool ipv6, preferH3;
  final DnsMode mode;
  final FakeIpFilterMode fakeIpFilterMode;
  final List<String> fakeIpFilter, bootstrap, proxyServers, directServers;

  DnsSettings withTarget(RouteTarget target) => copyWith(target: target);

  DnsSettings copyWith({
    RouteTarget? target,
    List<String>? primary,
    List<String>? fallback,
    String? listen,
    bool? ipv6,
    bool? preferH3,
    DnsMode? mode,
    List<String>? fakeIpFilter,
    FakeIpFilterMode? fakeIpFilterMode,
    List<String>? bootstrap,
    List<String>? proxyServers,
    List<String>? directServers,
  }) => DnsSettings(
    target: target ?? this.target,
    primary: primary ?? this.primary,
    fallback: fallback ?? this.fallback,
    listen: listen ?? this.listen,
    ipv6: ipv6 ?? this.ipv6,
    preferH3: preferH3 ?? this.preferH3,
    mode: mode ?? this.mode,
    fakeIpFilter: fakeIpFilter ?? this.fakeIpFilter,
    fakeIpFilterMode: fakeIpFilterMode ?? this.fakeIpFilterMode,
    bootstrap: bootstrap ?? this.bootstrap,
    proxyServers: proxyServers ?? this.proxyServers,
    directServers: directServers ?? this.directServers,
  );

  static String? endpoint(String input) {
    if (input.contains(RegExp(r'[\s#%]'))) return null;
    final ip = InternetAddress.tryParse(input);
    if (ip != null) {
      final host = ip.type == InternetAddressType.IPv6
          ? '[${ip.address}]'
          : ip.address;
      return 'tcp://$host:53';
    }
    final uri = Uri.tryParse(input);
    if (uri == null ||
        !['https', 'tls', 'tcp', 'udp', 'quic', 'h3'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        (uri.hasPort && (uri.port < 1 || uri.port > 65535)) ||
        (!['https', 'h3'].contains(uri.scheme) &&
            (uri.path.isNotEmpty || uri.hasQuery))) {
      return null;
    }
    return uri.toString();
  }

  Map<String, dynamic> toJson() => {
    'target': target.key,
    'primary': primary,
    'fallback': fallback,
    'listen': listen,
    'ipv6': ipv6,
    'preferH3': preferH3,
    'mode': mode.name,
    'fakeIpFilter': fakeIpFilter,
    'fakeIpFilterMode': fakeIpFilterMode.name,
    'bootstrap': bootstrap,
    'proxyServers': proxyServers,
    'directServers': directServers,
  };

  factory DnsSettings.fromJson(Map<String, dynamic> json) => DnsSettings(
    target: json['target'] == null
        ? RouteTarget.direct
        : RouteTarget.fromKey(json['target']),
    primary: (json['primary'] as List?)?.cast<String>() ?? defaultPrimary,
    fallback: (json['fallback'] as List?)?.cast<String>() ?? defaultFallback,
    listen: json['listen'] as String? ?? '',
    ipv6: json['ipv6'] == true,
    preferH3: json['preferH3'] == true,
    mode: switch (json['mode']) {
      'proxy' => DnsMode.proxy,
      'redirHost'
          when json['target'] is String &&
              RouteTarget.fromKey(json['target']).isVpn =>
        DnsMode.proxy,
      _ => DnsMode.fakeIp,
    },
    fakeIpFilter:
        (json['fakeIpFilter'] as List?)?.cast<String>() ?? defaultFakeIpFilter,
    fakeIpFilterMode: enumSetting(
      FakeIpFilterMode.values,
      json['fakeIpFilterMode'],
      FakeIpFilterMode.blacklist,
    ),
    bootstrap: (json['bootstrap'] as List?)?.cast<String>() ?? defaultBootstrap,
    proxyServers:
        (json['proxyServers'] as List?)?.cast<String>() ?? const ['system'],
    directServers: (json['directServers'] as List?)?.cast<String>() ?? const [],
  );
}

enum InboundProtocol {
  socks('SOCKS5', 'socks'),
  http('HTTP', 'http');

  const InboundProtocol(this.label, this.coreType);
  final String label, coreType;
}

class ProxyInbound {
  const ProxyInbound({
    required this.id,
    required this.name,
    required this.protocol,
    required this.address,
    required this.port,
    this.username = '',
    this.password = '',
  });

  final String id, name, address;
  final String username, password;
  final InboundProtocol protocol;
  final int port;
  String get coreName => 'vrout-in-$id';
  bool get requiresAuth => username.isNotEmpty || password.isNotEmpty;
  String get endpoint =>
      address.contains(':') ? '[$address]:$port' : '$address:$port';

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'protocol': protocol.name,
    'address': address,
    'port': port,
    if (requiresAuth) ...{'username': username, 'password': password},
  };

  factory ProxyInbound.fromJson(Map<String, dynamic> json) => ProxyInbound(
    id: json['id'] as String,
    name: json['name'] as String,
    protocol: InboundProtocol.values.byName(json['protocol'] as String),
    address: json['address'] as String,
    port: json['port'] as int,
    username: json['username'] as String? ?? '',
    password: json['password'] as String? ?? '',
  );
}

class Routing {
  Routing({
    required List<RouteRule> rules,
    DnsSettings? dns,
    this.options = const CoreOptions(),
    this.rulePresets = const [],
    this.fallback = RouteTarget.direct,
    this.profiles = const [],
    this.placed = const [],
    this.inbounds = const [],
    this.corePath = '',
    this.networkInterface = '',
    this.tun = false,
    this.systemProxy = false,
    this.port = 7890,
  }) : rules = rules.any((rule) => rule.kind == RuleKind.dns)
           ? rules.where((rule) => rule.kind != RuleKind.dns).toList()
           : rules,
       dns =
           dns ??
           DnsSettings(
             target:
                 rules
                     .where(
                       (rule) =>
                           rule.kind == RuleKind.dns &&
                           rule.enabled &&
                           rule.target.isAssigned,
                     )
                     .firstOrNull
                     ?.target ??
                 RouteTarget.direct,
           );

  final List<RouteRule> rules;
  final DnsSettings dns;
  final CoreOptions options;
  RouteTarget get effectiveDnsTarget => tun ? dns.target : RouteTarget.direct;
  bool get usesFakeDns =>
      effectiveDnsTarget.isVpn && dns.mode == DnsMode.fakeIp;

  final List<RulePreset> rulePresets;
  final RouteTarget fallback;
  final List<Subscription> profiles;
  final List<RouteTarget> placed;
  final List<ProxyInbound> inbounds;
  final String corePath;
  final String networkInterface;
  final bool tun;
  final bool systemProxy;
  final int port;

  bool sameConfigurationAs(Routing other) =>
      identical(rules, other.rules) &&
      identical(rulePresets, other.rulePresets) &&
      identical(dns, other.dns) &&
      _coreNetworkingMatches(other) &&
      identical(profiles, other.profiles) &&
      identical(inbounds, other.inbounds) &&
      fallback.key == other.fallback.key &&
      corePath == other.corePath &&
      networkInterface == other.networkInterface &&
      port == other.port &&
      tun == other.tun &&
      systemProxy == other.systemProxy;

  bool _coreNetworkingMatches(Routing other) =>
      options.ipv6 == other.options.ipv6 &&
      options.tunStack == other.options.tunStack &&
      options.bypassLocal == other.options.bypassLocal;

  factory Routing.initial() => Routing(rules: const []);

  Routing copyWith({
    List<RouteRule>? rules,
    DnsSettings? dns,
    CoreOptions? options,
    List<RulePreset>? rulePresets,
    RouteTarget? fallback,
    List<Subscription>? profiles,
    List<RouteTarget>? placed,
    List<ProxyInbound>? inbounds,
    String? corePath,
    String? networkInterface,
    bool? tun,
    bool? systemProxy,
    int? port,
  }) => Routing(
    rules: rules ?? this.rules,
    dns: dns ?? this.dns,
    options: options ?? this.options,
    rulePresets: rulePresets ?? this.rulePresets,
    fallback: fallback ?? this.fallback,
    profiles: profiles ?? this.profiles,
    placed: placed ?? this.placed,
    inbounds: inbounds ?? this.inbounds,
    corePath: corePath ?? this.corePath,
    networkInterface: networkInterface ?? this.networkInterface,
    tun: tun ?? this.tun,
    systemProxy: systemProxy ?? this.systemProxy,
    port: port ?? this.port,
  );

  bool available(RouteTarget target) =>
      target.isAssigned &&
      (!target.isVpn ||
          profiles.any(
            (profile) =>
                profile.id == target.profile &&
                profile.nodes.any((node) => node.name == target.node),
          ));

  RulePreset? rulePreset(String id) =>
      rulePresets.where((preset) => preset.id == id).firstOrNull;

  String ruleTitle(RouteRule rule) => switch (rule.kind) {
    RuleKind.preset => rulePreset(rule.value)?.name ?? rule.title,
    RuleKind.dns => RuleKind.dns.label,
    _ => rule.title,
  };

  String ruleSubtitle(RouteRule rule) => switch (rule.kind) {
    RuleKind.preset => 'IP, домены и процессы',
    RuleKind.ready =>
      rule.entries.isEmpty
          ? 'Локальный список'
          : 'Готовый список · ${rule.entries.length}',
    RuleKind.dns => 'TCP и UDP · порт 53',
    RuleKind.geo => 'Категория геобазы',
    _ => rule.value,
  };

  List<RouteTarget> get graphTargets {
    final candidates = [
      RouteTarget.direct,
      RouteTarget.block,
      ...placed,
      for (final rule in rules)
        if (rule.target.isVpn) rule.target,
      if (fallback.isVpn) fallback,
      if (dns.target.isVpn) dns.target,
    ];
    return {
      for (final target in candidates)
        if (!target.isVpn || target.profile.isNotEmpty) target.key: target,
    }.values.toList();
  }

  Map<String, dynamic> toJson() => {
    'rules': rules,
    'dns': dns,
    'options': options,
    'rulePresets': rulePresets,
    'fallback': fallback.key,
    'profiles': profiles,
    'placed': placed.map((target) => target.key).toList(),
    'inbounds': inbounds,
    'corePath': corePath,
    'networkInterface': networkInterface,
    'tun': tun,
    'systemProxy': systemProxy,
    'port': port,
  };

  factory Routing.fromJson(
    Map<String, dynamic> json, {
    void Function()? onRemovedOutput,
  }) {
    const removedKind = 'ZAPRET';
    RouteTarget migrateTarget(RouteTarget target) {
      if (target.kind != removedKind) return target;
      onRemovedOutput?.call();
      return RouteTarget.block;
    }

    final saved = (json['rules'] as List).map((e) {
      final rule = RouteRule.fromJson(e);
      if (rule.target.kind == removedKind) {
        return rule.withTarget(
          migrateTarget(rule.target),
          enabled: rule.enabled,
        );
      }
      return rule.target.isVpn && rule.target.profile.isEmpty
          ? rule.withTarget(RouteTarget.unassigned, enabled: false)
          : rule;
    }).toList();
    final fallback = migrateTarget(RouteTarget.fromKey(json['fallback']));
    final rawDns = json['dns'] as Map<String, dynamic>?;
    final dns = rawDns == null ? null : DnsSettings.fromJson(rawDns);
    final placed = (json['placed'] as List? ?? [])
        .cast<String>()
        .map(RouteTarget.fromKey)
        .where((target) => target.kind != removedKind)
        .toList();
    const oldExamples = [
      RouteRule(
        'local',
        'Локальная сеть',
        RuleKind.network,
        '192.168.0.0/16',
        RouteTarget.direct,
      ),
      RouteRule(
        'github',
        'GitHub',
        RuleKind.suffix,
        'github.com',
        RouteTarget.unassigned,
        enabled: false,
      ),
      RouteRule(
        'telemetry',
        'Телеметрия',
        RuleKind.suffix,
        'telemetry.example',
        RouteTarget.block,
      ),
    ];
    final wasStock =
        dns == null &&
        json['positions'] == null &&
        json['manualPositions'] == null &&
        placed.isEmpty &&
        fallback.key == RouteTarget.direct.key &&
        saved.length == oldExamples.length &&
        jsonEncode(saved) == jsonEncode(oldExamples);
    return Routing(
      rules: wasStock ? const [] : saved,
      dns: dns?.withTarget(migrateTarget(dns.target)),
      rulePresets: (json['rulePresets'] as List? ?? [])
          .map((value) => RulePreset.fromJson(value as Map<String, dynamic>))
          .toList(),
      profiles: (json['profiles'] as List)
          .map((e) => Subscription.fromJson(e))
          .toList(),
      fallback: fallback,
      placed: placed,
      inbounds: (json['inbounds'] as List? ?? [])
          .map((item) => ProxyInbound.fromJson(item as Map<String, dynamic>))
          .toList(),
      corePath: json['corePath'],
      options: CoreOptions.fromJson(json['options']),
      networkInterface: json['networkInterface'] as String? ?? '',
      tun: json['tun'],
      systemProxy: json['systemProxy'] as bool? ?? false,
      port: json['port'],
    );
  }
}
