import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vrout/geobases.dart';
import 'package:vrout/mihomo.dart';
import 'package:vrout/routing.dart';

List<int> field(int number, List<int> bytes) => [
  number << 3 | 2,
  bytes.length,
  ...bytes,
];

List<int> site(String host) => field(1, [
  ...field(1, utf8.encode('TEST')),
  ...field(2, [8, 3, ...field(2, utf8.encode(host))]),
]);

final ip = field(1, [
  ...field(1, utf8.encode('LOCAL')),
  ...field(2, [
    ...field(1, [203, 0, 113, 0]),
    16,
    24,
  ]),
]);

void main() {
  test('loads native geodata, separates equal tags and preserves the cache on failure', () async {
    final root = await Directory.systemTemp.createTemp('vrout-geo-');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await server.close(force: true);
      await root.delete(recursive: true);
    });
    var valid = true;
    server.listen((request) async {
      request.response.add(switch (request.uri.path) {
        '/first' => valid ? site('first.test') : ip,
        '/second' => site('second.test'),
        _ => ip,
      });
      await request.response.close();
    });
    Uri url(String name) => Uri.parse('http://127.0.0.1:${server.port}/$name');
    final repository = GeoRepository(root.path);
    final first = await repository.add('First', GeoKind.geosite, url('first'));
    final second = await repository.add(
      'Second',
      GeoKind.geosite,
      url('second'),
    );
    final network = await repository.add('IP', GeoKind.geoip, url('ip'));
    expect(await repository.categories(first), [(tag: 'test', count: 1)]);
    valid = false;
    await expectLater(repository.refresh(first), throwsFormatException);
    expect(await repository.categories(first), [(tag: 'test', count: 1)]);
    final work = await root.createTemp('config-');
    final routing = Routing.initial().copyWith(
      rules: [
        for (final (source, tag) in [
          (first, 'test'),
          (second, 'test'),
          (network, 'local'),
        ])
          RouteRule(
            source.id,
            tag,
            RuleKind.geo,
            '${source.id}:$tag',
            RouteTarget.block,
          ),
        const RouteRule(
          'app',
          'Application',
          RuleKind.process,
          'Minecraft.exe',
          RouteTarget.block,
        ),
      ],
    );
    final config = await Mihomo.writeConfig(
      routing,
      work,
      geobases: repository,
    );
    expect(config['geodata-mode'], isTrue);
    expect(
      config['rules'],
      containsAll([
        'GEOSITE,VROUT1,REJECT',
        'GEOSITE,VROUT2,REJECT',
        'GEOIP,VROUT3,REJECT,no-resolve',
        'PROCESS-NAME,Minecraft.exe,REJECT',
      ]),
    );
    final merged = latin1.decode(
      await File('${work.path}/GeoSite.dat').readAsBytes(),
    );
    expect(merged, contains('first.test'));
    expect(merged, contains('second.test'));
    final executable = Platform.environment['VROUT_TEST_MIHOMO'];
    if (executable != null) {
      config.remove('mixed-port');
      (config['dns'] as Map).remove('listen');
      final session = await CoreSession.open(executable, work, config);
      await session.close();
    }
  });
}
