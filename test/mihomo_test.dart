import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vrout/core_options.dart';
import 'package:vrout/mihomo.dart';
import 'package:vrout/routing.dart';
import 'package:vrout/telemetry.dart';

Future<int> freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

const localRules = [
  'IP-CIDR,127.0.0.0/8,DIRECT,no-resolve',
  'IP-CIDR,10.0.0.0/8,DIRECT,no-resolve',
  'IP-CIDR,172.16.0.0/12,DIRECT,no-resolve',
  'IP-CIDR,192.168.0.0/16,DIRECT,no-resolve',
  'IP-CIDR,169.254.0.0/16,DIRECT,no-resolve',
  'IP-CIDR6,::1/128,DIRECT,no-resolve',
  'IP-CIDR6,fc00::/7,DIRECT,no-resolve',
  'IP-CIDR6,fe80::/10,DIRECT,no-resolve',
];

Future<void> waitForSample(bool Function() ready, String field) async {
  final deadline = DateTime.now().add(const Duration(seconds: 6));
  while (!ready() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 80));
  }
  expect(ready(), isTrue, reason: 'Expected mihomo telemetry for $field');
}

void main() {
  final executable = Platform.environment['VROUT_TEST_MIHOMO'];
  test(
    'persists advanced DNS and core options and emits them in the config',
    () async {
      final work = await Directory.systemTemp.createTemp('vrout-core-options-');
      addTearDown(() => work.delete(recursive: true));
      final routing = Routing(
        rules: [],
        tun: true,
        options: const CoreOptions(
          tunStack: TunStack.mips,
          ipv6: false,
          bypassLocal: false,
        ),
        dns: const DnsSettings(
          listen: '127.0.0.1:1053',
          ipv6: true,
          preferH3: true,
          mode: DnsMode.fakeIp,
          fakeIpFilter: ['+.example.org'],
          fakeIpFilterMode: FakeIpFilterMode.whitelist,
          bootstrap: ['1.1.1.1'],
          proxyServers: ['9.9.9.9'],
          directServers: ['8.8.8.8'],
        ),
      );
      final saved = Routing.fromJson(
        jsonDecode(jsonEncode(routing)) as Map<String, dynamic>,
      );
      final config = await Mihomo.writeConfig(saved, work);
      expect(config['ipv6'], isFalse);
      expect(config['tun']['stack'], 'mips');
      expect(
        (config['rules'] as List).any((rule) => localRules.contains(rule)),
        isFalse,
      );
      expect(config['dns'], containsPair('listen', '127.0.0.1:1053'));
      expect(config['dns'], containsPair('ipv6', true));
      expect(config['dns'], containsPair('prefer-h3', true));
      expect(config['dns'], containsPair('enhanced-mode', 'redir-host'));
      expect(config['dns'], containsPair('fake-ip-filter', ['+.example.org']));
      expect(config['dns'], containsPair('fake-ip-filter-mode', 'whitelist'));
      expect(config['dns'], containsPair('default-nameserver', ['1.1.1.1']));
      expect(
        config['dns'],
        containsPair('proxy-server-nameserver', ['9.9.9.9']),
      );
      expect(config['dns'], containsPair('direct-nameserver', ['8.8.8.8']));
    },
  );

  test(
    'uses HEAD without keepalive, TCP without HTTP and ICMP on Windows',
    () async {
      final destination = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => destination.close(force: true));
      final requests = <String>[];
      destination.listen((request) {
        requests.add(request.method);
        request.response.statusCode = HttpStatus.noContent;
        unawaited(request.response.close());
      });
      final core = Mihomo(() {});
      final uri = Uri.parse('http://127.0.0.1:${destination.port}/ping');
      final routing = Routing(
        rules: [],
        corePath: executable!,
        options: const CoreOptions(
          pingMethod: PingMethod.head,
          keepAlive: false,
        ),
      );
      expect(
        await core.measureDelay(routing, RouteTarget.direct, url: uri),
        greaterThanOrEqualTo(1),
      );
      expect(requests, ['HEAD']);
      expect(
        await core.measureDelay(
          routing.copyWith(
            options: routing.options.copyWith(pingMethod: PingMethod.tcp),
          ),
          RouteTarget.direct,
          url: uri,
        ),
        greaterThanOrEqualTo(1),
      );
      expect(requests, ['HEAD']);
      if (Platform.isWindows) {
        expect(
          await core.measureDelay(
            routing.copyWith(
              options: routing.options.copyWith(pingMethod: PingMethod.icmp),
            ),
            RouteTarget.direct,
            url: uri,
          ),
          greaterThanOrEqualTo(1),
        );
      }
    },
    skip: executable == null
        ? 'Set VROUT_TEST_MIHOMO to the vrout mihomo executable.'
        : false,
  );

  test('rejects duplicate and occupied custom inbound ports', () async {
    final occupied = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(occupied.close);
    final inbound = ProxyInbound(
      id: 'occupied',
      name: 'Occupied',
      protocol: InboundProtocol.http,
      address: '127.0.0.1',
      port: occupied.port,
    );
    final work = await Directory.systemTemp.createTemp('vrout-inbound-test-');
    addTearDown(() => work.delete(recursive: true));
    await expectLater(
      Mihomo.writeConfig(
        Routing(rules: [], port: occupied.port, inbounds: [inbound]),
        work,
      ),
      throwsA(isA<MihomoException>()),
    );
    await expectLater(
      Mihomo(() {}).checkInboundPort(inbound),
      throwsA(isA<MihomoException>()),
    );
  });

  test(
    'enforces independent HTTP and SOCKS5 credentials in mihomo',
    () async {
      final destination = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => destination.close(force: true));
      destination.listen((request) async {
        request.response.write('through HTTP inbound');
        await request.response.close();
      });
      final leases = <ServerSocket>[];
      for (var index = 0; index < 3; index++) {
        leases.add(await ServerSocket.bind(InternetAddress.loopbackIPv4, 0));
      }
      final [httpPort, socksPort, defaultPort] = leases
          .map((socket) => socket.port)
          .toList();
      await Future.wait(leases.map((socket) => socket.close()));
      final routing = Routing(
        rules: [],
        corePath: executable!,
        port: defaultPort,
        inbounds: [
          ProxyInbound(
            id: 'web',
            name: 'Web',
            protocol: InboundProtocol.http,
            address: '127.0.0.1',
            port: httpPort,
            username: 'web-test',
            password: 'local-http-pass',
          ),
          ProxyInbound(
            id: 'socket',
            name: 'Socket',
            protocol: InboundProtocol.socks,
            address: '127.0.0.1',
            port: socksPort,
            username: 'socket-test',
            password: 'local-socks-pass',
          ),
        ],
      );
      final saved = Routing.fromJson(jsonDecode(jsonEncode(routing)));
      expect(saved.inbounds.map((item) => item.name), ['Web', 'Socket']);
      final core = Mihomo(() {});
      addTearDown(core.stop);
      await core.start(saved);

      final http = HttpClient()..findProxy = (_) => 'PROXY 127.0.0.1:$httpPort';
      addTearDown(() => http.close(force: true));
      final url = Uri.parse('http://127.0.0.1:${destination.port}/');
      final unauthenticated = await (await http.getUrl(url)).close();
      expect(
        unauthenticated.statusCode,
        HttpStatus.proxyAuthenticationRequired,
      );
      await unauthenticated.drain<void>();
      final request = await http.getUrl(url);
      request.headers.set(
        HttpHeaders.proxyAuthorizationHeader,
        'Basic ${base64Encode(utf8.encode('web-test:local-http-pass'))}',
      );
      final response = await request.close();
      expect(await utf8.decoder.bind(response).join(), 'through HTTP inbound');

      for (final (password, success) in [
        ('incorrect', false),
        ('local-socks-pass', true),
      ]) {
        final socket = await Socket.connect('127.0.0.1', socksPort);
        final responses = StreamIterator(socket);
        try {
          socket.add([5, 2, 0, 2]);
          await socket.flush();
          expect(
            await responses.moveNext().timeout(const Duration(seconds: 3)),
            isTrue,
          );
          expect(responses.current, [5, 2]);
          final login = utf8.encode('socket-test');
          final secret = utf8.encode(password);
          socket.add([1, login.length, ...login, secret.length, ...secret]);
          await socket.flush();
          expect(
            await responses.moveNext().timeout(const Duration(seconds: 3)),
            isTrue,
          );
          expect(responses.current[1] == 0, success);
        } finally {
          socket.destroy();
          await responses.cancel();
        }
      }
    },
    skip: executable == null,
  );

  test('migrates every retired Zapret route to the block output', () async {
    const retired = RouteTarget('ZAPRET');
    const rule = RouteRule(
      'example',
      'Example',
      RuleKind.suffix,
      'example.test',
      retired,
    );
    final json =
        jsonDecode(
              jsonEncode(
                Routing(
                  rules: [rule],
                  dns: DnsSettings(target: retired),
                  fallback: retired,
                  tun: true,
                  placed: [retired, RouteTarget.direct],
                ),
              ),
            )
            as Map<String, dynamic>;
    json['positions'] = {
      retired.key: [100, 200],
    };
    json['zapretProfile'] = 'general.bat';
    var warned = false;
    final routing = Routing.fromJson(
      json,
      onRemovedOutput: () => warned = true,
    );
    expect(warned, isTrue);
    expect(routing.graphTargets.map((target) => target.kind), [
      'DIRECT',
      'REJECT',
    ]);
    expect(routing.toJson(), isNot(contains('positions')));
    expect(jsonEncode(routing), isNot(contains('zapretProfile')));

    final work = await Directory.systemTemp.createTemp('vrout-migration-');
    addTearDown(() => work.delete(recursive: true));
    final config = await Mihomo.writeConfig(routing, work);
    expect(config['rules'], contains('DOMAIN-SUFFIX,example.test,REJECT'));
    expect(config['rules'], contains('MATCH,REJECT'));
    expect(config['dns']['nameserver'], contains('rcode://refused'));

    json.remove('dns');
    json['rules'].add(
      const RouteRule('dns', 'DNS', RuleKind.dns, '', retired).toJson(),
    );
    expect(Routing.fromJson(json).dns.target.kind, 'REJECT');
  });

  test(
    'loads ready graph rules as mihomo classical providers',
    () async {
      const rule = RouteRule(
        'graph-1',
        'Fixture',
        RuleKind.ready,
        'fixture',
        RouteTarget.block,
        entries: [
          'DOMAIN-SUFFIX,fixture.test',
          'PROCESS-NAME,Fixture.exe',
          'IP-CIDR,203.0.113.0/24,no-resolve',
          'IP-CIDR6,2001:db8::/32,no-resolve',
        ],
      );
      final original = Routing(rules: [rule]);
      final routing = Routing.fromJson(
        jsonDecode(jsonEncode(original)) as Map<String, dynamic>,
      );
      expect(routing.rules.single.entries, rule.entries);
      final work = await Directory.systemTemp.createTemp('vrout-ready-rules-');
      addTearDown(() => work.delete(recursive: true));
      final config = await Mihomo.writeConfig(routing, work);
      expect(config['rules'], contains('RULE-SET,vrout-rules-0,REJECT'));
      final session = await CoreSession.open(
        executable!,
        work,
        config..remove('mixed-port'),
      );
      addTearDown(session.close);
      final result = await session.get('/providers/rules');
      expect(result['providers']['vrout-rules-0']['ruleCount'], 4);
    },
    skip: executable == null,
  );

  for (final (output, mode) in [
    ('DIRECT', DnsMode.fakeIp),
    ('VPN', DnsMode.fakeIp),
    ('VPN', DnsMode.proxy),
    ('DIRECT', DnsMode.proxy),
    ('REJECT', DnsMode.proxy),
  ]) {
    final throughVpn = output == 'VPN';
    final otherTrafficViaVpn = output == 'DIRECT';
    final fakeIp = throughVpn && mode == DnsMode.fakeIp;
    final blocked = output == 'REJECT';
    test('TUN DNS applies ${mode.name} over $output', () async {
      final upstream = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(upstream.close);
      var queries = 0;
      Uint8List replyTo(List<int> request) {
        queries++;
        final missing = request[13] == 'm'.codeUnitAt(0);
        final reply = Uint8List.fromList([
          ...request,
          if (!missing) ...[
            0xc0,
            0x0c,
            0,
            1,
            0,
            1,
            0,
            0,
            0,
            30,
            0,
            4,
            203,
            0,
            113,
            42,
          ],
        ]);
        reply[2] = 0x81;
        reply[3] = missing ? 0x83 : 0x80;
        reply[7] = missing ? 0 : 1;
        return reply;
      }

      upstream.listen((event) {
        if (event != RawSocketEvent.read) return;
        final packet = upstream.receive();
        if (packet == null) return;
        upstream.send(replyTo(packet.data), packet.address, packet.port);
      });
      final dnsViaRelay = throughVpn && mode == DnsMode.proxy;
      final relay = dnsViaRelay || otherTrafficViaVpn
          ? await ServerSocket.bind(InternetAddress.loopbackIPv4, 0)
          : null;
      if (relay != null) {
        addTearDown(relay.close);
        relay.listen((socket) {
          var connected = false;
          final received = <int>[];
          socket.listen((bytes) {
            received.addAll(bytes);
            if (!connected) {
              final request = latin1.decode(received);
              final end = request.indexOf('\r\n\r\n');
              if (end < 0) return;
              expect(request, startsWith('CONNECT 192.0.2.53:53 '));
              socket.write('HTTP/1.1 200 Connection established\r\n\r\n');
              received.removeRange(0, end + 4);
              connected = true;
            }
            if (received.length < 2) return;
            final size = received[0] * 256 + received[1];
            if (received.length < size + 2) return;
            final answer = replyTo(received.sublist(2, size + 2));
            socket.add([answer.length >> 8, answer.length & 255, ...answer]);
            received.removeRange(0, size + 2);
          }, onDone: socket.destroy);
        });
      }
      final work = await Directory.systemTemp.createTemp('vrout-fake-dns-');
      addTearDown(() => work.delete(recursive: true));
      final routing = Routing(
        tun: true,
        rules: [],
        fallback: otherTrafficViaVpn
            ? const RouteTarget('VPN', 'fixture', 'Relay')
            : RouteTarget.direct,
        profiles: [
          if (throughVpn || otherTrafficViaVpn)
            Subscription(
              'fixture',
              'Fixture',
              '',
              relay == null
                  ? '{"proxies":[{"name":"Relay","type":"direct","udp":true}]}'
                  : '{"proxies":[{"name":"Relay","type":"http","server":"127.0.0.1","port":${relay.port}}]}',
              const [VpnNode('Relay', 'Test')],
            ),
        ],
        dns: DnsSettings(
          mode: mode,
          target: switch (output) {
            'VPN' => const RouteTarget('VPN', 'fixture', 'Relay'),
            'REJECT' => RouteTarget.block,
            _ => RouteTarget.direct,
          },
          primary: [
            if (!dnsViaRelay)
              'udp://127.0.0.1:${upstream.port}'
            else
              'tcp://192.0.2.53:53',
          ],
          fallback: [],
          directServers: ['udp://127.0.0.1:${upstream.port}'],
        ),
      );
      final config = await Mihomo.writeConfig(routing, work);
      expect(config['dns']['enhanced-mode'], fakeIp ? 'fake-ip' : 'redir-host');
      expect(config['dns']['fake-ip-lookup'], fakeIp ? isTrue : isNull);
      expect(
        config['dns']['nameserver'].single,
        blocked
            ? 'rcode://refused'
            : endsWith(throughVpn ? '#vrout-out-1' : '#DIRECT'),
      );
      if (throughVpn) {
        expect(config['dns']['use-hosts'], isFalse);
        expect(config['dns']['use-system-hosts'], isFalse);
        expect(config['rules'].first, 'DST-PORT,53,vrout-out-1');
      }
      expect(
        config['dns']['direct-nameserver'],
        output == 'DIRECT' ? routing.dns.directServers : isNull,
      );
      final withFallback = await Mihomo.writeConfig(
        routing.copyWith(dns: routing.dns.copyWith(fallback: ['9.9.9.9'])),
        work,
      );
      expect(
        withFallback['dns']['fallback'],
        blocked
            ? isNull
            : ['tcp://9.9.9.9:53#${throughVpn ? 'vrout-out-1' : 'DIRECT'}'],
      );
      final port = await freePort();
      config['dns']['listen'] = '127.0.0.1:$port';
      final lines = <String>[];
      final session = await CoreSession.open(
        executable!,
        work,
        config
          ..remove('mixed-port')
          ..remove('tun'),
        onLine: lines.add,
      );
      addTearDown(session.close);

      Future<Uint8List> query(String label) async {
        final client = await RawDatagramSocket.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        try {
          final response = Completer<Uint8List>();
          client.listen((event) {
            if (event != RawSocketEvent.read) return;
            final packet = client.receive();
            if (packet != null && !response.isCompleted) {
              response.complete(packet.data);
            }
          });
          client.send(
            [
              0x12,
              0x34,
              1,
              0,
              0,
              1,
              0,
              0,
              0,
              0,
              0,
              0,
              label.length,
              ...ascii.encode(label),
              7,
              ...ascii.encode('example'),
              0,
              0,
              1,
              0,
              1,
            ],
            InternetAddress.loopbackIPv4,
            port,
          );
          return await response.future.timeout(const Duration(seconds: 6));
        } finally {
          client.close();
        }
      }

      final answer = await query('present');
      if (blocked) {
        expect(answer[3] & 0x0f, 5);
        expect(queries, 0);
        return;
      }
      expect(queries, 1, reason: 'DNS reply: $answer\n${lines.join('\n')}');
      expect(answer[7], 1);
      final address = answer.sublist(answer.length - 4);
      if (fakeIp) {
        expect(address.take(2), [198, 19]);
      } else {
        expect(address, [203, 0, 113, 42]);
      }
      final missing = await query('missing');
      expect(queries, 2);
      expect(missing[3] & 0x0f, 3);
      expect(missing[7], 0);
    }, skip: executable == null);
  }

  test(
    'uses the backup after an unresponsive primary for A and MX queries',
    () async {
      final primary = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final fallback = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(primary.close);
      addTearDown(fallback.close);
      var backups = 0;
      fallback.listen((event) {
        if (event != RawSocketEvent.read) return;
        final request = fallback.receive();
        if (request == null) return;
        backups++;
        final response = Uint8List.fromList(request.data)
          ..[2] = 0x81
          ..[3] = 0x80;
        fallback.send(response, request.address, request.port);
      });
      final work = await Directory.systemTemp.createTemp('vrout-dns-fallback-');
      addTearDown(() => work.delete(recursive: true));
      final config = await Mihomo.writeConfig(
        Routing(
          rules: [],
          dns: DnsSettings(
            primary: ['udp://127.0.0.1:${primary.port}'],
            fallback: ['udp://127.0.0.1:${fallback.port}'],
          ),
        ),
        work,
      );
      final session = await CoreSession.open(
        executable!,
        work,
        config..remove('mixed-port'),
      );
      addTearDown(session.close);
      final results = await Future.wait([
        for (final type in ['A', 'MX'])
          session.get(
            '/dns/query?name=vrout-backup.example&type=$type',
            timeout: const Duration(seconds: 6),
          ),
      ]);
      expect(results.map((response) => response['Status']), [0, 0]);
      expect(backups, 2);
    },
    skip: executable == null,
  );

  test('DNS uses the VPN output selected on the graph', () async {
    final relay = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(relay.close);
    final upstream = Completer<String>();
    final backup = Completer<String>();
    relay.listen((client) async {
      try {
        final first = await const Utf8Decoder()
            .bind(client)
            .transform(const LineSplitter())
            .first;
        if (first.startsWith('CONNECT 1.1.1.1:443 ') && !upstream.isCompleted) {
          upstream.complete(first);
        }
        if (first.startsWith('CONNECT 9.9.9.9:53 ') && !backup.isCompleted) {
          backup.complete(first);
        }
      } finally {
        client.destroy();
      }
    });
    final profile = Subscription(
      'fixture',
      'Fixture',
      '',
      jsonEncode({
        'proxies': [
          {
            'name': 'Relay',
            'type': 'http',
            'server': '127.0.0.1',
            'port': relay.port,
          },
        ],
      }),
      const [VpnNode('Relay', 'Http')],
    );
    final routing = Routing(
      tun: true,
      profiles: [profile],
      rules: const [],
      dns: const DnsSettings(
        target: RouteTarget('VPN', 'fixture', 'Relay'),
        primary: ['https://1.1.1.1/dns-query'],
        fallback: ['9.9.9.9'],
      ),
    );
    final work = await Directory.systemTemp.createTemp(
      'vrout-test-dns-outbound-',
    );
    addTearDown(() => work.delete(recursive: true));
    final withoutTun = await Mihomo.writeConfig(
      routing.copyWith(tun: false),
      work,
    );
    expect(withoutTun['rules'], [
      ...localRules,
      'DST-PORT,53,DIRECT',
      'MATCH,DIRECT',
    ]);
    expect(withoutTun['dns']['nameserver'], [
      'https://1.1.1.1/dns-query#DIRECT',
    ]);
    expect(withoutTun['dns']['fallback'], ['tcp://9.9.9.9:53#DIRECT']);
    expect(withoutTun['dns']['enhanced-mode'], 'redir-host');
    final config = await Mihomo.writeConfig(routing, work);
    config['log-level'] = 'debug';
    final logs = <String>[];
    final session = await CoreSession.open(
      executable!,
      work,
      config
        ..remove('mixed-port')
        ..remove('tun'),
      onLine: logs.add,
    );
    addTearDown(session.close);
    final query = expectLater(
      session.get('/dns/query?name=vrout-fixture.example&type=A'),
      throwsA(anything),
    );
    final request = await upstream.future.timeout(
      const Duration(seconds: 4),
      onTimeout: () => fail(logs.join('\n')),
    );
    expect(request, startsWith('CONNECT 1.1.1.1:443 '));
    final retry = await backup.future.timeout(
      const Duration(seconds: 4),
      onTimeout: () => fail(logs.join('\n')),
    );
    expect(retry, startsWith('CONNECT 9.9.9.9:53 '));
    await query;
  }, skip: executable == null);
  test(
    'compiles named IP, domain and process conditions with one output',
    () async {
      const preset = RulePreset(
        'discord',
        'Discord',
        ['192.0.2.7', '203.0.113.0/24', '2001:db8::1', '2001:db8:1::/48'],
        ['discord.com', '*.discord.com', 'discord'],
        ['Discord.exe'],
      );
      final routing = Routing(
        rules: const [
          RouteRule(
            'block',
            'Discord',
            RuleKind.preset,
            'discord',
            RouteTarget.block,
          ),
        ],
        rulePresets: const [preset],
      );
      final work = await Directory.systemTemp.createTemp('vrout-test-rules-');
      addTearDown(() => work.delete(recursive: true));
      final saved = Routing.fromJson(jsonDecode(jsonEncode(routing)));
      final config = await Mihomo.writeConfig(saved, work);
      expect(config['rules'], [
        ...localRules,
        'DST-PORT,53,DIRECT',
        'IP-CIDR,192.0.2.7/32,REJECT,no-resolve',
        'IP-CIDR,203.0.113.0/24,REJECT,no-resolve',
        'IP-CIDR6,2001:db8::1/128,REJECT,no-resolve',
        'IP-CIDR6,2001:db8:1::/48,REJECT,no-resolve',
        'DOMAIN,discord.com,REJECT',
        'DOMAIN-WILDCARD,*.discord.com,REJECT',
        'DOMAIN-KEYWORD,discord,REJECT',
        'PROCESS-NAME,Discord.exe,REJECT',
        'MATCH,DIRECT',
      ]);
      if (executable != null) {
        final session = await CoreSession.open(
          executable,
          work,
          config..remove('mixed-port'),
        );
        addTearDown(session.close);
        final rules = await session.get('/rules');
        expect(rules['rules'], hasLength(10 + localRules.length));
      }
    },
  );

  test(
    'the DNS block also configures the resolver used by TUN',
    () async {
      final work = await Directory.systemTemp.createTemp(
        'vrout-test-dns-rule-',
      );
      addTearDown(() => work.delete(recursive: true));
      final routing = Routing(
        tun: true,
        rules: const [
          RouteRule('dns', 'DNS', RuleKind.dns, '', RouteTarget.block),
        ],
      );
      final config = await Mihomo.writeConfig(routing, work);
      expect(config['rules'], [
        ...localRules,
        'DST-PORT,53,REJECT',
        'MATCH,DIRECT',
      ]);
      expect(config['tun']['dns-hijack'], ['any:53', 'tcp://any:53']);
      expect(config['dns']['enhanced-mode'], 'redir-host');
      final session = await CoreSession.open(
        executable!,
        work,
        config
          ..remove('mixed-port')
          ..remove('tun'),
      );
      addTearDown(session.close);
      final result = await session.get(
        '/dns/query?name=vrout-fixture.example&type=A',
      );
      expect(result['Status'], 5);
    },
    skip: executable == null,
  );

  test('reports the occupied local port separately from TUN', () async {
    final occupied = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(occupied.close);
    final core = Mihomo(() {});
    addTearDown(core.stop);
    await expectLater(
      core.start(
        Routing(rules: [], corePath: executable!, port: occupied.port),
      ),
      throwsA(
        isA<MihomoException>().having(
          (error) => error.message,
          'message',
          contains('локальный порт ${occupied.port}'),
        ),
      ),
    );
    expect(core.running, isFalse);
  }, skip: executable == null);

  test(
    'imports subscriptions and routes HTTP through the selected server',
    () async {
      final core = Mihomo(() {});
      addTearDown(core.stop);
      final direct = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => direct.close(force: true));
      direct.listen((request) {
        request.response.write('direct');
        request.response.close();
      });
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => upstream.close(force: true));
      upstream.listen((request) async {
        if (request.method != 'CONNECT') {
          request.response.write('selected vpn node');
          await request.response.close();
          return;
        }
        final connection = await request.response.detachSocket(
          writeHeaders: false,
        );
        connection.write('HTTP/1.1 200 Connection Established\r\n\r\n');
        const body = 'selected vpn node';
        connection.listen((data) async {
          if (ascii.decode(data, allowInvalid: true).startsWith('HEAD ')) {
            connection.write(
              'HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n',
            );
            await connection.flush();
            connection.destroy();
            return;
          }
          connection.write(
            'HTTP/1.1 200 OK\r\n'
            'Content-Length: ${body.length}\r\nConnection: close\r\n\r\n$body',
          );
          await connection.flush();
          connection.destroy();
        });
      });
      final subscription = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => subscription.close(force: true));
      subscription.listen((request) {
        const node =
            'vless://50e2a763-97a8-4c7f-8b7a-afd165e00475@example.com:443?security=tls#Example';
        request.response.write(switch (request.uri.path) {
          '/uri' => node,
          '/base64' => base64Encode(utf8.encode(node)),
          _ =>
            '''
proxies:
  - name: "Fixture [test]+"
    type: http
    server: 127.0.0.1
    port: ${upstream.port}
  - name: "Decoy"
    type: http
    server: 127.0.0.1
    port: ${direct.port}
''',
        });
        request.response.close();
      });
      Future<Subscription> load(String path) => Mihomo.import(
        corePath: executable!,
        id: path,
        name: 'Test Fixture',
        url: 'http://127.0.0.1:${subscription.port}/$path',
      );
      expect((await load('uri')).nodes.single.name, 'Example');
      expect((await load('base64')).nodes.single.name, 'Example');
      final profile = await load('yaml');
      expect(
        profile.nodes.map((node) => node.name),
        containsAll(['Decoy', 'Fixture [test]+']),
      );
      final port = await freePort();
      await core.start(
        Routing(
          corePath: executable!,
          profiles: [profile],
          port: port,
          fallback: RouteTarget.block,
          rules: [
            const RouteRule(
              'block-loopback',
              'Block loopback',
              RuleKind.network,
              '127.0.0.1/32',
              RouteTarget.block,
            ),
            RouteRule(
              'vpn',
              'VPN',
              RuleKind.domain,
              'vpn.example',
              RouteTarget('VPN', profile.id, 'Fixture [test]+'),
            ),
            const RouteRule(
              'block',
              'Block',
              RuleKind.domain,
              'blocked.example',
              RouteTarget.block,
            ),
          ],
        ),
      );
      expect(core.version, isNotEmpty);
      await waitForSample(() => (core.stats.memory ?? 0) > 0, 'core memory');
      final tunnel = await Socket.connect(InternetAddress.loopbackIPv4, port);
      addTearDown(tunnel.destroy);
      tunnel.write(
        'CONNECT 127.0.0.1:${direct.port} HTTP/1.1\r\nHost: 127.0.0.1:${direct.port}\r\n\r\n',
      );
      await tunnel.flush();
      await waitForSample(
        () => core.stats.active.any(
          (entry) => entry.target == '127.0.0.1:${direct.port}',
        ),
        'active connections',
      );
      tunnel.destroy();
      final client = HttpClient()..findProxy = (_) => 'PROXY 127.0.0.1:$port';
      addTearDown(() => client.close(force: true));
      Future<String> get(String url) async {
        final request = await client.getUrl(Uri.parse(url));
        final response = await request.close().timeout(
          const Duration(seconds: 3),
        );
        if (response.statusCode != 200) {
          throw HttpException(
            'HTTP ${response.statusCode} for $url\n'
            '${core.logs.take(6).map((entry) => entry.line).join('\n')}',
          );
        }
        return response.transform(utf8.decoder).join();
      }

      expect(await get('http://127.0.0.1:${direct.port}/direct'), 'direct');
      expect(await get('http://vpn.example/'), 'selected vpn node');
      final latency = await core.measureDelay(
        core.activeRouting!,
        RouteTarget('VPN', profile.id, 'Fixture [test]+'),
        url: Uri.parse('http://latency.example/check'),
      );
      expect(latency, inInclusiveRange(0, 4000));
      await expectLater(get('http://blocked.example/'), throwsA(anything));
      await waitForSample(() => core.stats.down.total > 0, 'download total');
      await waitForSample(
        () => core.stats.recent.any(
          (entry) =>
              entry.target == 'vpn.example:80' &&
              entry.outbound.contains('Fixture [test]+'),
        ),
        'recent requests',
      );
      expect(
        core.logs.any(
          (entry) =>
              entry.line.contains('blocked.example') &&
              entry.line.contains('REJECT'),
        ),
        isTrue,
      );
      final original = core.activeRouting!;
      final occupied = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(occupied.close);
      await expectLater(
        core.replace(original.copyWith(port: occupied.port)),
        throwsA(isA<MihomoException>()),
      );
      expect(core.activeRouting, same(original));
      expect(await get('http://127.0.0.1:${direct.port}/direct'), 'direct');
      await core.stop();
      expect(core.running, isFalse);
    },
    skip: executable == null
        ? 'Set VROUT_TEST_MIHOMO to the mihomo executable.'
        : false,
  );

  test(
    'records DNS queries received by the core',
    () async {
      final work = await Directory.systemTemp.createTemp('vrout-test-dns-');
      addTearDown(() => work.delete(recursive: true));
      final resolver = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(resolver.close);
      resolver.listen((event) {
        if (event != RawSocketEvent.read) return;
        final request = resolver.receive();
        if (request == null || request.data.length < 12) return;
        final reply = Uint8List.fromList(request.data);
        reply[2] = 0x81;
        reply[3] = 0x83;
        resolver.send(reply, request.address, request.port);
      });
      final stats = MihomoStats();
      final session = await CoreSession.open(executable!, work, {
        'dns': {
          'enable': true,
          'nameserver': ['udp://127.0.0.1:${resolver.port}'],
        },
        'rules': ['MATCH,REJECT'],
      });
      addTearDown(() async {
        stats.detach();
        await session.close();
      });
      stats.attach(session.port, session.secret);
      await waitForSample(() => stats.memory != null, 'core memory');
      await session.get('/dns/query?name=telemetry.example&type=A');
      await waitForSample(
        () => stats.dns.any(
          (entry) =>
              entry.target == 'telemetry.example.' ||
              entry.target == 'telemetry.example',
        ),
        'DNS query history',
      );
    },
    skip: executable == null
        ? 'Set VROUT_TEST_MIHOMO to the mihomo executable.'
        : false,
  );
}
