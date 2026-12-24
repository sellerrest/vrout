enum PingMethod { get, head, tcp, icmp }

enum TunStack { mixed, gvisor, system, mips }

enum DnsMode { proxy, fakeIp }

enum FakeIpFilterMode { blacklist, whitelist, rule }

T enumSetting<T extends Enum>(List<T> values, Object? key, T fallback) =>
    values.where((value) => value.name == key).firstOrNull ?? fallback;

class CoreOptions {
  const CoreOptions({
    this.timeout = 8000,
    this.testUrl = defaultTestUrl,
    this.pingMethod = PingMethod.get,
    this.keepAlive = true,
    this.ipv6 = true,
    this.tunStack = TunStack.mixed,
    this.bypassLocal = true,
  });

  static const defaultTestUrl = 'https://www.gstatic.com/generate_204';
  final int timeout;
  final String testUrl;
  final PingMethod pingMethod;
  final bool keepAlive, ipv6, bypassLocal;
  final TunStack tunStack;

  CoreOptions withPingFrom(CoreOptions preferences) => copyWith(
    timeout: preferences.timeout,
    testUrl: preferences.testUrl,
    pingMethod: preferences.pingMethod,
    keepAlive: preferences.keepAlive,
  );

  static Uri? parseTestUrl(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        (uri.hasPort && (uri.port < 1 || uri.port > 65535))) {
      return null;
    }
    return uri;
  }

  CoreOptions copyWith({
    int? timeout,
    String? testUrl,
    PingMethod? pingMethod,
    bool? keepAlive,
    bool? ipv6,
    TunStack? tunStack,
    bool? bypassLocal,
  }) => CoreOptions(
    timeout: timeout ?? this.timeout,
    testUrl: testUrl ?? this.testUrl,
    pingMethod: pingMethod ?? this.pingMethod,
    keepAlive: keepAlive ?? this.keepAlive,
    ipv6: ipv6 ?? this.ipv6,
    tunStack: tunStack ?? this.tunStack,
    bypassLocal: bypassLocal ?? this.bypassLocal,
  );

  Map<String, Object> toJson() => {
    'timeout': timeout,
    'testUrl': testUrl,
    'pingMethod': pingMethod.name,
    'keepAlive': keepAlive,
    'ipv6': ipv6,
    'tunStack': tunStack.name,
    'bypassLocal': bypassLocal,
  };

  factory CoreOptions.fromJson(Object? source) {
    if (source is! Map) return const CoreOptions();
    final url = source['testUrl'];
    final timeout = source['timeout'];
    return CoreOptions(
      timeout: timeout is int && timeout >= 1 && timeout <= 60000
          ? timeout
          : 8000,
      testUrl: url is String && parseTestUrl(url) != null
          ? url
          : defaultTestUrl,
      pingMethod: enumSetting(
        PingMethod.values,
        source['pingMethod'],
        PingMethod.get,
      ),
      keepAlive: source['keepAlive'] != false,
      ipv6: source['ipv6'] != false,
      tunStack: enumSetting(
        TunStack.values,
        source['tunStack'],
        TunStack.mixed,
      ),
      bypassLocal: source['bypassLocal'] != false,
    );
  }
}
