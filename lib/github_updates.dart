import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'routing.dart';

enum UpdateComponent {
  app('VROUT', 'vrout'),
  core('Ядро mihomo', 'vrout-core'),
  rules('Списки правил', 'vrout-rules');

  const UpdateComponent(this.label, this.repo);
  final String label, repo;
  String get owner => 'sellerrest';
}

class BinaryRelease {
  const BinaryRelease(this.version, this.url, this.sha256, {this.notes = ''});
  final String version, sha256;
  final String notes;
  final Uri url;

  bool newerThan(String? current) {
    List<int> parts(String value) => RegExp(
      r'\d+',
    ).allMatches(value).map((match) => int.parse(match[0]!)).toList();
    if (current == null) return true;
    final next = parts(version), old = parts(current);
    for (var i = 0; i < 4; i++) {
      final diff =
          (i < next.length ? next[i] : 0) - (i < old.length ? old[i] : 0);
      if (diff != 0) return diff > 0;
    }
    return false;
  }
}

class ReadyRule {
  ReadyRule(this.id, this.entries, Uint8List ico) : icon = iconPng(ico);

  final String id;
  final List<String> entries;
  final Uint8List? icon;

  String get name => switch (id.toLowerCase()) {
    'discord' => 'Discord',
    'telegram' => 'Telegram',
    'yandex' => 'Яндекс',
    _ => id.replaceAll(RegExp(r'[-_]'), ' '),
  };

  static Uint8List? iconPng(Uint8List bytes) {
    if (bytes.length < 6) return null;
    final data = ByteData.sublistView(bytes);
    if (data.getUint16(0, Endian.little) != 0 ||
        data.getUint16(2, Endian.little) != 1) {
      return null;
    }
    var nearest = 257;
    Uint8List? result;
    for (var i = 0; i < data.getUint16(4, Endian.little); i++) {
      final entry = 6 + i * 16;
      if (entry + 16 > bytes.length) break;
      final width = bytes[entry] == 0 ? 256 : bytes[entry];
      final distance = (width - 32).abs();
      final length = data.getUint32(entry + 8, Endian.little);
      final offset = data.getUint32(entry + 12, Endian.little);
      if (distance < nearest &&
          length >= 8 &&
          offset + length <= bytes.length &&
          data.getUint32(offset) == 0x89504e47 &&
          data.getUint32(offset + 4) == 0x0d0a1a0a) {
        nearest = distance;
        result = Uint8List.sublistView(bytes, offset, offset + length);
      }
    }
    return result;
  }

  static List<String> validate(Iterable<dynamic> values) {
    const kinds = {
      'DOMAIN': RuleKind.domain,
      'DOMAIN-SUFFIX': RuleKind.suffix,
      'DOMAIN-KEYWORD': RuleKind.keyword,
      'DOMAIN-WILDCARD': RuleKind.wildcard,
      'IP-CIDR': RuleKind.network,
      'IP-CIDR6': RuleKind.network6,
      'PROCESS-NAME': RuleKind.process,
    };
    final rules = <String>[];
    for (final value in values) {
      if (value is! String) throw const FormatException('Строка правила');
      final parts = value.split(',');
      final kind = kinds[parts.first];
      if (kind == null ||
          parts.length < 2 ||
          kind.validate(parts[1]) != null ||
          (parts.length != 2 &&
              !(parts.length == 3 &&
                  parts[2] == 'no-resolve' &&
                  (kind == RuleKind.network || kind == RuleKind.network6)))) {
        throw FormatException('Условие списка: ${parts.first}');
      }
      rules.add(value);
    }
    if (rules.isEmpty) throw const FormatException('Пустой список');
    return List.unmodifiable(rules);
  }
}

class RuleCatalog {
  const RuleCatalog(this.revision, this.items);
  final String revision;
  final List<ReadyRule> items;

  String get version => revision.substring(0, 7);

  factory RuleCatalog.decode(String json) {
    final data = jsonDecode(json) as Map<String, dynamic>;
    final revision = data['revision'] as String;
    if (!GithubUpdates.gitSha.hasMatch(revision)) {
      throw const FormatException('Версия списков правил');
    }
    return RuleCatalog(revision, [
      for (final item in data['items'] as List)
        ReadyRule(
          item['id'] as String,
          ReadyRule.validate(item['entries'] as List),
          base64Decode(item['icon'] as String),
        ),
    ]);
  }
}

class GithubUpdates {
  GithubUpdates()
    : _http = HttpClient()..connectionTimeout = const Duration(seconds: 8);

  final HttpClient _http;
  static final gitSha = RegExp(r'^[a-f0-9]{40}$');
  static const _timeout = Duration(seconds: 15);

  void close() => _http.close(force: true);

  Uri _api(UpdateComponent component, String path) => Uri.https(
    'api.github.com',
    '/repos/${component.owner}/${component.repo}/$path',
  );

  Future<HttpClientResponse> _response(Uri url) async {
    final request = await _http.getUrl(url).timeout(_timeout);
    request.headers.set(HttpHeaders.userAgentHeader, 'vrout-updater');
    final response = await request.close().timeout(_timeout);
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>().timeout(_timeout);
      throw HttpException('GitHub HTTP ${response.statusCode}', uri: url);
    }
    return response;
  }

  Future<Map<String, dynamic>> _json(Uri uri) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in (await _response(uri)).timeout(_timeout)) {
      if (bytes.length + chunk.length > 4 * 1024 * 1024) {
        throw const FormatException('Ответ GitHub слишком большой');
      }
      bytes.add(chunk);
    }
    return jsonDecode(utf8.decode(bytes.takeBytes())) as Map<String, dynamic>;
  }

  Future<BinaryRelease> latestBinary(
    UpdateComponent component, {
    bool appInstaller = false,
  }) async {
    final data = await _json(_api(component, 'releases/latest'));
    final tag = data['tag_name'] as String;
    final pattern = switch (component) {
      UpdateComponent.core => r'^v\d+\.\d+\.\d+-vrout\.\d+$',
      _ => r'^v\d+\.\d+\.\d+$',
    };
    if (!RegExp(pattern).hasMatch(tag)) {
      throw const FormatException('Тег релиза');
    }
    final version = tag.startsWith('v') ? tag.substring(1) : tag;
    final assetName = switch (component) {
      UpdateComponent.core => 'mihomo-windows-x64.exe',
      UpdateComponent.app =>
        appInstaller
            ? 'vrout-$version-windows-x64-setup.exe'
            : 'vrout-$version-windows-x64.zip',
      UpdateComponent.rules => 'vrout-rules.zip',
    };
    final url =
        'https://github.com/${component.owner}/${component.repo}/releases/download/$tag/$assetName';
    for (final asset in data['assets'] as List) {
      final digest = asset['digest'];
      if (asset['name'] == assetName &&
          asset['browser_download_url'] == url &&
          digest is String &&
          RegExp(r'^sha256:[a-f0-9]{64}$').hasMatch(digest)) {
        return BinaryRelease(
          version,
          Uri.parse(url),
          digest.substring(7),
          notes: (data['body'] as String? ?? '').trim(),
        );
      }
    }
    throw const FormatException(
      'В релизе нет нужного файла с контрольной суммой',
    );
  }

  Future<void> download(BinaryRelease release, File file) async {
    final response = await _response(release.url);
    final stream = response.timeout(_timeout);
    var size = 0;
    final sink = file.openWrite();
    try {
      await sink.addStream(
        stream.map((chunk) {
          size += chunk.length;
          if (size > 200 * 1024 * 1024) {
            throw const FormatException('Файл слишком большой');
          }
          return chunk;
        }),
      );
    } finally {
      await sink.close();
    }
    if ((await sha256.bind(file.openRead()).first).toString() !=
        release.sha256) {
      throw const FormatException(
        'Контрольная сумма файла отличается от релиза GitHub',
      );
    }
  }
}
