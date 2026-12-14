import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vrout/mihomo.dart';
import 'package:vrout/routing.dart';
import 'package:vrout/windows_network.dart';

Future<int> freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  final executable = Platform.environment['VROUT_TEST_MIHOMO'];
  final serverExecutable =
      Platform.environment['VROUT_TEST_XHTTP_SERVER'] ?? executable;

  test(
    'imports HWID subscriptions and measures VLESS XHTTP through mihomo',
    () async {
      if (Platform.isWindows) {
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(WindowsNetwork.channel, (
          call,
        ) async {
          expect(call.method, 'subscriptionDevice');
          return ['vrout-fixture-machine', 'Fixture', 'Test Device'];
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(WindowsNetwork.channel, null),
        );
      }
      final work = await Directory.systemTemp.createTemp('vrout-xhttp-test-');
      addTearDown(() => work.delete(recursive: true));
      const uuid = '50e2a763-97a8-4c7f-8b7a-afd165e00475';
      final listenerPort = await freePort();
      final wsPort = await freePort();
      final peer = await CoreSession.open(serverExecutable!, work, {
        'log-level': 'debug',
        'hosts': {'probe.vrout.test': '127.0.0.1'},
        'listeners': [
          {
            'name': 'xhttp-local',
            'type': 'vless',
            'port': listenerPort,
            'listen': '127.0.0.1',
            'allow-insecure': true,
            'users': [
              {'username': 'test', 'uuid': uuid},
            ],
            'xhttp-config': {
              'path': '/vrout-test',
              'host': 'xhttp.example',
              'mode': 'packet-up',
            },
          },
          {
            'name': 'ws-local',
            'type': 'vless',
            'port': wsPort,
            'listen': '127.0.0.1',
            'allow-insecure': true,
            'users': [
              {'username': 'test', 'uuid': uuid},
            ],
            'ws-path': '/vrout-ws',
          },
        ],
        'rules': ['MATCH,DIRECT'],
      });
      addTearDown(peer.close);

      final destination = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => destination.close(force: true));
      var probeCount = 0;
      destination.listen((request) async {
        if (request.uri.path == '/latency') {
          expect(request.method, 'HEAD');
          probeCount++;
          if (probeCount.isOdd) {
            await Future<void>.delayed(const Duration(milliseconds: 600));
          }
          await request.response.close();
          return;
        }
        request.response.write('XHTTP end to end');
        request.response.close();
      });
      final probe = Uri.parse('http://127.0.0.1:${destination.port}/latency');
      const nodeName = 'Test-XHTTP / [local]';

      String link(String type) =>
          'vless://$uuid@127.0.0.1:$listenerPort?type=$type&security=none'
          '&host=xhttp.example&path=%2Fvrout-test&mode=packet-up'
          '#${Uri.encodeComponent(nodeName)}';
      final external = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => external.close(force: true));
      addTearDown(() => origin.close(force: true));
      final seen = <String, Map<String, String?>>{};
      void record(String label, HttpRequest request) {
        seen[label] = {
          for (final header in [
            'user-agent',
            'x-hwid',
            'x-device-name',
            'x-device-model',
            'x-device-os',
            'x-ver-os',
            'x-device-arch',
            'x-device-locale',
            'x-app-version',
          ])
            header: request.headers.value(header),
        };
      }

      external.listen((request) {
        record('external', request);
        request.response.write(
          base64Url
              .encode(
                utf8.encode(
                  '#profile-title: Архивный профиль\r\n'
                  '#subscription-userinfo: download=512; total=0\r\n'
                  '${link('splithttp')}',
                ),
              )
              .replaceAll('=', ''),
        );
        request.response.close();
      });
      origin.listen((request) {
        final path = request.uri.path;
        record(path, request);
        switch (path) {
          case '/start':
            request.response.redirect(Uri.parse('/link'));
          case '/redirect':
            request.response.redirect(
              Uri.parse('http://127.0.0.1:${external.port}/file'),
            );
          case '/ws':
            request.response.write(
              'vless://$uuid@127.0.0.1:$wsPort?type=ws&security=none'
              '&path=%2Fvrout-ws#Test-WebSocket',
            );
            request.response.close();
          case '/link':
            request.response.headers.set(
              'Profile-Title',
              'base64:${base64.encode(utf8.encode('Подписка XHTTP'))}',
            );
            request.response.headers.set(
              'subscription-userinfo',
              'upload=16; download=48; total=128; expire=1893456000',
            );
            request.response.write(
              '#profile-title: Резервное имя\n'
              '#announce: Поддержка доступна в чате\n'
              '${link('xhttp')}',
            );
            request.response.close();
          default:
            request.response.write(link('xhttp'));
            request.response.close();
        }
      });

      Future<Subscription> load(String path, {bool hwid = false}) =>
          Mihomo.import(
            corePath: executable!,
            id: path,
            name: 'XHTTP local',
            url: 'http://127.0.0.1:${origin.port}$path',
            userAgent: 'Fixture-test/1.0',
            sendHwid: hwid,
          );
      final plain = await load('/plain');
      expect(plain.sendHwid, isFalse);
      final canonical = await load('/start', hwid: true);
      final legacy = await load('/redirect', hwid: true);
      final websocket = await load('/ws');

      expect(seen['/plain']!['x-hwid'], isNull);
      expect(
        seen.values.map((entry) => entry['user-agent']),
        everyElement('Fixture-test/1.0'),
      );
      final hwid = seen['/start']!['x-hwid'];
      expect(hwid, matches(r'^[a-f0-9]{64}$'));
      expect(seen['/link']!['x-hwid'], hwid);
      expect(seen['/redirect']!['x-hwid'], hwid);
      expect(
        seen['external']!.entries
            .where((entry) => entry.key != 'user-agent')
            .map((entry) => entry.value),
        everyElement(isNull),
      );
      if (Platform.isWindows) {
        expect(seen['/link']!['x-device-model'], 'Fixture Test Device');
        expect(seen['/link']!['x-device-os'], 'Windows');
      }
      expect(seen['/link']!['x-ver-os'], isNotEmpty);
      expect(seen['/link']!['x-device-name'], isNotEmpty);
      expect(seen['/link']!['x-device-arch'], isNotEmpty);
      expect(canonical.userAgent, 'Fixture-test/1.0');
      expect(canonical.sendHwid, isTrue);
      expect(canonical.metadata.title, 'Подписка XHTTP');
      expect(canonical.metadata.description, 'Поддержка доступна в чате');
      expect(canonical.metadata.usedBytes, 64);
      expect(canonical.metadata.totalBytes, 128);
      expect(canonical.metadata.expiresAt, DateTime.utc(2030));
      expect(legacy.metadata.title, 'Архивный профиль');
      expect(legacy.metadata.usedBytes, 512);
      expect(legacy.metadata.totalBytes, 0);
      expect(legacy.nodes.single.name, nodeName);

      final core = Mihomo(() {});
      addTearDown(core.stop);
      for (final profile in [canonical, legacy, websocket]) {
        final port = await freePort();
        final outgoing = RouteTarget(
          'VPN',
          profile.id,
          profile.nodes.single.name,
        );
        final routing = Routing(
          corePath: executable!,
          port: port,
          profiles: [profile],
          rules: [],
          fallback: outgoing,
        );
        await core.start(routing);
        final client = HttpClient()..findProxy = (_) => 'PROXY 127.0.0.1:$port';
        try {
          final request = await client.getUrl(
            Uri.parse('http://probe.vrout.test:${destination.port}/probe'),
          );
          final response = await request.close().timeout(
            const Duration(seconds: 5),
          );
          expect(
            response.statusCode,
            200,
            reason: core.logs.take(7).map((log) => log.line).join('\n'),
          );
          expect(
            await response.transform(utf8.decoder).join(),
            'XHTTP end to end',
          );
          expect(
            core.logs.any((entry) => entry.line.contains(outgoing.node)),
            isTrue,
          );
          final before = probeCount;
          final delay = await core.measureDelay(routing, outgoing, url: probe);
          expect(probeCount, before + 2);
          expect(delay, inInclusiveRange(1, 599));
        } finally {
          client.close(force: true);
          await core.stop();
        }
      }
      final before = probeCount;
      final offline = Routing(
        corePath: executable!,
        profiles: [canonical],
        rules: [],
      );
      final delay = await core.measureDelay(
        offline,
        RouteTarget('VPN', canonical.id, nodeName),
        url: probe,
      );
      expect(probeCount, before + 2);
      expect(delay, inInclusiveRange(1, 599));
    },
    skip: executable == null
        ? 'Set VROUT_TEST_MIHOMO to the mihomo executable.'
        : false,
  );
}
