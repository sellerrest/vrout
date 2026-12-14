import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'github_updates.dart';

typedef LocalProvider = ({File file, String behavior, String format});

class LocalRule {
  const LocalRule(
    this.group,
    this.tag,
    this.folder,
    this.count,
    this.icon, {
    this.displayName,
  });

  final String group, tag, folder;
  final int count;
  final Uint8List? icon;
  final String? displayName;

  static final _reference = RegExp(
    r'^local:fixnet:(geosite|geoip|services):([a-z0-9!_.-]+)$',
  );
  static final _tag = RegExp(r'^[a-z0-9!_.-]+$');
  static final releaseVersion = RegExp(r'^\d+\.\d+\.\d+$');
  static final _metadata = RegExp(r'[^,\r\n]+,');

  static bool isLocal(String id) => id.startsWith('local:fixnet:');
  static bool _validTag(String tag) =>
      tag != '.' && tag != '..' && _tag.hasMatch(tag);

  String get id => 'local:fixnet:$group:$tag';
  bool get isService => group == 'services';

  String get name =>
      displayName ??
      switch (tag) {
        'discord' => 'Discord',
        'telegram' => 'Telegram',
        'yandex' => 'Яндекс',
        'youtube' => 'YouTube',
        'github' => 'GitHub',
        'roblox' => 'Roblox',
        'chatgpt' => 'ChatGPT',
        _ => tag.toUpperCase(),
      };

  String get subtitle =>
      "${isService
          ? 'Условий'
          : group == 'geoip'
          ? 'GeoIP'
          : 'GeoSite'} · $count";

  static Iterable<String> _roots(String dataDirectory) sync* {
    if (installedPack(dataDirectory) case final managed?) yield managed.root;
    yield '$dataDirectory/local-rule-packs/Fixnet';
    yield '${File(Platform.resolvedExecutable).parent.path}/local-rule-packs/Fixnet';
  }

  static ({String version, String root})? installedPack(String dataDirectory) {
    final storage = '$dataDirectory/rules-packs';
    try {
      final version = File('$storage/current').readAsStringSync().trim();
      if (!releaseVersion.hasMatch(version)) return null;
      final root = '$storage/$version';
      return File('$root/catalog.json').existsSync()
          ? (version: version, root: root)
          : null;
    } on FileSystemException {
      return null;
    }
  }

  static Future<List<LocalRule>> load(String dataDirectory) =>
      Isolate.run(() => _load(dataDirectory));

  static List<LocalRule> _load(String dataDirectory) {
    for (final root in _roots(dataDirectory)) {
      if (File('$root/catalog.json').existsSync()) return _readPack(root);
    }
    return [];
  }

  static List<LocalRule> _readPack(String root) {
    final data = jsonDecode(File('$root/catalog.json').readAsStringSync());
    if (data['version'] != 1) {
      throw const FormatException('Неизвестный формат каталога правил');
    }
    return [
      for (final item in data['items'])
        if (const ['geoip', 'geosite', 'services'].contains(item['group']) &&
            item['id'] is String &&
            _validTag(item['id']) &&
            item['count'] is int &&
            item['count'] > 0)
          _fromCatalogItem(root, item),
    ];
  }

  static Future<void> validatePack(String root) => Isolate.run(() {
    final starter = File('$root/starter-catalog.json');
    RuleCatalog.decode(starter.readAsStringSync());
    final items = _readPack(root);
    if (items.isEmpty ||
        items.map((item) => item.id).toSet().length != items.length ||
        !File('$root/search.tsv').existsSync() ||
        items.any((item) => !File('${item.folder}/rules.yaml').existsSync())) {
      throw const FormatException('Архив списков правил неполный');
    }
  });

  static LocalRule _fromCatalogItem(String root, Map<String, dynamic> item) {
    final group = item['group'] as String, tag = item['id'] as String;
    final folder = '$root/$group/$tag';
    final ico = File('$folder/icon.ico');
    Uint8List? icon;
    try {
      if (ico.existsSync() && ico.lengthSync() < 512 * 1024) {
        icon = ReadyRule.iconPng(ico.readAsBytesSync());
      }
    } on FileSystemException {
      // The rule remains selectable without its icon.
    }
    return LocalRule(
      group,
      tag,
      folder,
      item['count'] as int,
      icon,
      displayName: item['name'] as String?,
    );
  }

  static Future<Set<String>> search(List<LocalRule> candidates, String query) =>
      Isolate.run(() async {
        if (candidates.isEmpty || query.isEmpty) return <String>{};
        final root = Directory(candidates.first.folder).parent.parent.path;
        final index = File('$root/search.tsv');
        if (!await index.exists()) return _search(candidates, query);
        final matches = <String>{};
        final allowed = candidates.map((item) => item.id).toSet();
        await for (final line
            in index
                .openRead()
                .transform(utf8.decoder)
                .transform(const LineSplitter())) {
          final separator = line.indexOf('\t');
          if (separator < 0 || line.indexOf(query, separator + 1) < 0) continue;
          final id = line.substring(0, separator);
          if (allowed.contains(id)) matches.add(id);
        }
        return matches;
      });

  static Set<String> _search(List<LocalRule> candidates, String query) {
    final matches = <String>{};
    for (final item in candidates) {
      try {
        final text = File(
          '${item.folder}/rules.yaml',
        ).readAsStringSync().toLowerCase();
        var hit = text.indexOf(query);
        while (hit >= 0) {
          final start = hit == 0 ? 0 : text.lastIndexOf('\n', hit - 1) + 1;
          final prefix = _metadata.matchAsPrefix(text, start);
          final options = item.group == 'geoip' && prefix != null
              ? text.indexOf(',no-resolve', prefix.end)
              : -1;
          if (prefix != null &&
              hit >= prefix.end &&
              (options < 0 || hit < options)) {
            matches.add(item.id);
            break;
          }
          hit = text.indexOf(query, hit + query.length);
        }
      } on FileSystemException {
        // A missing file cannot contribute a search result.
      }
    }
    return matches;
  }

  static Future<File?> _ruleFile(String id, String dataDirectory) async {
    final match = _reference.firstMatch(id);
    if (match == null || !_validTag(match[2]!)) return null;
    for (final root in _roots(dataDirectory)) {
      final source = File('$root/${match[1]}/${match[2]}/rules.yaml');
      if (await source.exists()) return source;
    }
    return null;
  }

  static Future<List<LocalProvider>> providers(
    String id,
    String dataDirectory,
  ) async {
    final source = await _ruleFile(id, dataDirectory);
    if (source == null) return [];
    final folder = source.parent.path;
    final networks = File('$folder/networks.txt');
    if (await networks.exists()) {
      return [(file: networks, behavior: 'ipcidr', format: 'text')];
    }
    final domains = File('$folder/domains.txt');
    if (await domains.exists()) {
      final patterns = File('$folder/patterns.yaml');
      return [
        (file: domains, behavior: 'domain', format: 'text'),
        if (await patterns.exists())
          (file: patterns, behavior: 'classical', format: 'yaml'),
      ];
    }
    return [(file: source, behavior: 'classical', format: 'yaml')];
  }

  static Future<List<String>> preview(String id, String dataDirectory) async {
    final source = await _ruleFile(id, dataDirectory);
    if (source == null) return [];
    return source
        .openRead()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .skip(1)
        .take(100)
        .map((line) {
          final entry = line.substring(4);
          return entry.startsWith('"') ? jsonDecode(entry) as String : entry;
        })
        .toList();
  }
}
