import 'dart:convert';
import 'dart:io';

import 'routing.dart';

class NetworkCheck {
  const NetworkCheck(
    this.ipv4,
    this.ipv6,
    this.resolver,
    this.subnet,
    this.route,
  );

  final (String, int)? ipv4, ipv6;
  final String? resolver, subnet;
  final String route;

  static const _timeout = Duration(seconds: 8);

  static Future<NetworkCheck> run(Routing? active) async {
    final proxy = active != null && !active.tun && active.systemProxy
        ? 'PROXY 127.0.0.1:${active.port}'
        : 'DIRECT';
    final results = await (
      _externalIp('api.ipify.org', InternetAddressType.IPv4, proxy),
      _externalIp('api6.ipify.org', InternetAddressType.IPv6, proxy),
      _systemDns(),
    ).wait;
    return NetworkCheck(
      results.$1,
      results.$2,
      results.$3['ns'],
      results.$3['ecs'],
      active?.tun == true
          ? 'Через TUN по активной схеме'
          : proxy != 'DIRECT'
          ? 'Через прокси vrout по активной схеме'
          : 'По системному маршруту',
    );
  }

  static Future<(String, int)?> _externalIp(
    String host,
    InternetAddressType type,
    String proxy,
  ) async {
    final client = HttpClient()..findProxy = (_) => proxy;
    final clock = Stopwatch()..start();
    try {
      return await (() async {
        final request = await client.getUrl(Uri.https(host, '/'));
        request.followRedirects = false;
        final response = await request.close();
        if (response.statusCode != HttpStatus.ok) return null;
        final bytes = <int>[];
        await for (final chunk in response) {
          if (bytes.length + chunk.length > 128) return null;
          bytes.addAll(chunk);
        }
        final address = InternetAddress.tryParse(ascii.decode(bytes).trim());
        if (address == null || address.type != type) return null;
        return (address.address, clock.elapsedMilliseconds);
      })().timeout(_timeout);
    } on Exception {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<Map<String, String>> _systemDns() async {
    if (!Platform.isWindows) return const {};
    Process? lookup;
    try {
      final windows = Platform.environment['SystemRoot'] ?? r'C:\Windows';
      lookup = await Process.start('$windows/System32/nslookup.exe', [
        '-timeout=3',
        '-retry=1',
        '-type=TXT',
        'whoami.ds.akahelp.net',
      ]);
      final (output, _, _) = await (
        lookup.stdout.transform(const Utf8Decoder(allowMalformed: true)).join(),
        lookup.stderr.drain<void>(),
        lookup.exitCode,
      ).wait.timeout(_timeout);
      final fields = <String, String>{};
      for (final match in RegExp(
        r'"(ns|ecs)"\s*"([^"]+)"',
      ).allMatches(output)) {
        final value = match[2]!.split('/').first;
        if (InternetAddress.tryParse(value) != null) {
          fields[match[1]!] = match[2]!;
        }
      }
      return fields;
    } on Exception {
      return const {};
    } finally {
      lookup?.kill();
    }
  }
}
