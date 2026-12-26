import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

enum GeoKind {
  geosite('GeoSite', 'GEOSITE', 'GeoSite.dat'),
  geoip('GeoIP', 'GEOIP', 'GeoIP.dat');

  const GeoKind(this.title, this.rule, this.filename);
  final String title, rule, filename;
}

class GeoSource {
  const GeoSource(this.id, this.name, this.kind, this.url);

  static const _upstream =
      'https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest';
  static const defaults = [
    GeoSource(
      'geosite',
      'MetaCubeX GeoSite',
      GeoKind.geosite,
      '$_upstream/geosite.dat',
    ),
    GeoSource(
      'geoip',
      'MetaCubeX GeoIP',
      GeoKind.geoip,
      '$_upstream/geoip.dat',
    ),
  ];

  final String id, name, url;
  final GeoKind kind;

  bool get builtIn => GeoKind.values.any((kind) => kind.name == id);

  static bool validId(String id) =>
      RegExp(r'^(geosite|geoip|custom-[0-9]+)$').hasMatch(id);

  static Uri? parseUrl(String text) {
    final uri = Uri.tryParse(text.trim());
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    return uri;
  }

  factory GeoSource.fromJson(Map<String, dynamic> json) => GeoSource(
    json['id'] as String,
    json['name'] as String,
    GeoKind.values.byName(json['kind'] as String),
    json['url'] as String,
  );

  Map<String, String> toJson() => {
    'id': id,
    'name': name,
    'kind': kind.name,
    'url': url,
  };
}

typedef GeoCategory = ({String tag, int count});
typedef GeoSelection = ({GeoSource source, GeoCategory category});

class GeoReference {
  const GeoReference(this.sourceId, this.tag);
  final String sourceId, tag;
  static final _tagPattern = RegExp(r'^[a-z0-9!_.-]+$');

  static GeoReference? parse(String value) {
    final parts = value.split(':');
    return parts.length == 2 &&
            GeoSource.validId(parts.first) &&
            _tagPattern.hasMatch(parts.last)
        ? GeoReference(parts.first, parts.last)
        : null;
  }

  @override
  String toString() => '$sourceId:$tag';
}

class GeoRepository {
  GeoRepository(String dataDirectory)
    : root = Directory('$dataDirectory/geobases');
  final Directory root;
  final _downloads = <String, Future<List<GeoCategory>>>{};
  static const _maxBytes = 64 * 1024 * 1024;
  static const _idleTimeout = Duration(seconds: 25);

  File _file(GeoSource source) {
    if (!GeoSource.validId(source.id)) {
      throw const FormatException('Некорректный идентификатор геобазы.');
    }
    return File('${root.path}/${source.id}.dat');
  }

  Future<List<GeoSource>> sources() async {
    final result = [...GeoSource.defaults];
    if (!await root.exists()) return result;
    final custom = <GeoSource>[];
    await for (final entity in root.list(followLinks: false)) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      try {
        final source = GeoSource.fromJson(
          jsonDecode(await entity.readAsString()) as Map<String, dynamic>,
        );
        if (!source.builtIn &&
            GeoSource.validId(source.id) &&
            GeoSource.parseUrl(source.url) != null &&
            await _file(source).exists()) {
          custom.add(source);
        }
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      } on ArgumentError {
        continue;
      } on FileSystemException {
        continue;
      }
    }
    custom.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return result..addAll(custom);
  }

  Future<List<GeoCategory>> categories(GeoSource source) async {
    final file = _file(source);
    if (!await file.exists()) return refresh(source);
    return _index(file.path, source.kind);
  }

  Future<List<GeoCategory>> refresh(GeoSource source) => _downloads.putIfAbsent(
    source.id,
    () => _download(source).whenComplete(() {
      _downloads.remove(source.id);
    }),
  );

  Future<GeoSource> add(String name, GeoKind kind, Uri url) async {
    final source = GeoSource(
      'custom-${DateTime.now().microsecondsSinceEpoch}',
      name.trim(),
      kind,
      url.toString(),
    );
    await refresh(source);
    final metadata = File('${root.path}/${source.id}.json');
    final temp = File('${metadata.path}.tmp');
    try {
      await temp.writeAsString(jsonEncode(source), flush: true);
      await temp.rename(metadata.path);
    } catch (_) {
      if (await _file(source).exists()) await _file(source).delete();
      rethrow;
    } finally {
      if (await temp.exists()) await temp.delete();
    }
    return source;
  }

  Future<List<GeoCategory>> _download(GeoSource source) async {
    final target = _file(source);
    final url = GeoSource.parseUrl(source.url);
    if (url == null) {
      throw const FormatException('Укажите ссылку HTTP или HTTPS.');
    }
    await root.create(recursive: true);
    final stage = await root.createTemp('download-');
    final file = File('${stage.path}/database.dat');
    final client = HttpClient()..connectionTimeout = _idleTimeout;
    try {
      final request = await client.getUrl(url).timeout(_idleTimeout);
      final response = await request.close().timeout(_idleTimeout);
      if (response.statusCode != HttpStatus.ok) {
        throw FormatException('Сервер ответил HTTP ${response.statusCode}.');
      }
      if (response.contentLength > _maxBytes) {
        throw const FormatException('Размер геобазы превышает 64 МБ.');
      }
      final output = await file.open(mode: FileMode.writeOnly);
      var length = 0;
      try {
        await for (final chunk in response.timeout(_idleTimeout)) {
          length += chunk.length;
          if (length > _maxBytes) {
            throw const FormatException('Размер геобазы превышает 64 МБ.');
          }
          await output.writeFrom(chunk);
        }
      } finally {
        await output.close();
      }
      final index = await _index(file.path, source.kind);
      await file.rename(target.path);
      return index;
    } finally {
      client.close(force: true);
      await stage.delete(recursive: true);
    }
  }

  static Future<List<GeoCategory>> _index(String path, GeoKind kind) =>
      Isolate.run(() async {
        final bytes = await File(path).readAsBytes();
        return [
          for (final entry in _entries(bytes, kind, validate: true).entries)
            (tag: entry.key, count: entry.value.count),
        ]..sort((a, b) => a.tag.compareTo(b.tag));
      });

  /// Combine selected categories into the session's native Mihomo databases.
  Future<Map<String, ({GeoKind kind, String alias})>> writeSelected(
    Set<String> values,
    Directory work,
  ) async {
    if (values.isEmpty) return {};
    final available = {for (final source in await sources()) source.id: source};
    final groups = <String, List<GeoReference>>{};
    for (final value in values) {
      final ref = GeoReference.parse(value);
      if (ref == null) throw const FormatException('Некорректное геоправило.');
      (groups[ref.sourceId] ??= []).add(ref);
    }
    final basePath = root.path;
    final workPath = work.path;
    return Isolate.run(() => _combine(basePath, workPath, available, groups));
  }

  static Future<Map<String, ({GeoKind kind, String alias})>> _combine(
    String basePath,
    String workPath,
    Map<String, GeoSource> available,
    Map<String, List<GeoReference>> groups,
  ) async {
    final databases = <GeoKind, BytesBuilder>{};
    final canonical = <GeoKind, Uint8List>{};
    final aliases = <String, ({GeoKind kind, String alias})>{};
    for (final group in groups.entries) {
      final source = available[group.key];
      final file = File('$basePath/${group.key}.dat');
      if (source == null || !await file.exists()) {
        throw FormatException(
          'Геобаза «${source?.name ?? group.key}» отсутствует.',
        );
      }
      final entries = _entries(
        await file.readAsBytes(),
        source.kind,
        validate: false,
      );
      if (entries['cn'] case final entry?) {
        canonical.putIfAbsent(source.kind, () => entry.bytes);
      }
      final database = databases.putIfAbsent(
        source.kind,
        () => BytesBuilder(copy: false),
      );
      for (final ref in group.value) {
        final entry = entries[ref.tag];
        if (entry == null) {
          throw FormatException(
            'Категория «${ref.tag}» отсутствует в «${source.name}».',
          );
        }
        final alias = 'VROUT${aliases.length + 1}';
        final renamed = BytesBuilder(copy: false);
        _addField(renamed, 1, utf8.encode(alias));
        for (final field in _Fields(entry.bytes).read()) {
          if (field.number != 1) renamed.add(field.encoded);
        }
        _addField(database, 1, renamed.takeBytes());
        aliases[ref.toString()] = (kind: source.kind, alias: alias);
      }
    }
    // Mihomo verifies that the file can load CN before reading any rule.
    final emptyProbe = BytesBuilder();
    _addField(emptyProbe, 1, utf8.encode('CN'));
    final fallback = emptyProbe.takeBytes();
    for (final database in databases.entries) {
      _addField(database.value, 1, canonical[database.key] ?? fallback);
      await File('$workPath/${database.key.filename}')
          .writeAsBytes(database.value.takeBytes());
    }
    return aliases;
  }
}

typedef _GeoEntry = ({Uint8List bytes, int count});

Map<String, _GeoEntry> _entries(
  Uint8List bytes,
  GeoKind kind, {
  required bool validate,
}) {
  final entries = <String, _GeoEntry>{};
  for (final group in _Fields(bytes).read()) {
    if (group.number != 1 || group.bytes == null) continue;
    final data = group.bytes!;
    String? tag;
    var count = 0;
    for (final field in _Fields(data).read()) {
      if (field.number == 1 && field.bytes != null) {
        tag = utf8.decode(field.bytes!).toLowerCase();
      }
      if (field.number == 2 && field.bytes != null) {
        if (validate) _validateRecord(field.bytes!, kind);
        count++;
      }
    }
    if (tag == null || !GeoReference._tagPattern.hasMatch(tag)) {
      throw const FormatException('Недопустимое имя категории геобазы.');
    }
    if (count != 0) {
      if (entries.containsKey(tag)) {
        throw FormatException('Категория «$tag» встречается дважды.');
      }
      entries[tag] = (bytes: data, count: count);
    }
  }
  if (entries.isEmpty) {
    throw FormatException('В файле нет категорий ${kind.title}.');
  }
  return entries;
}

void _validateRecord(Uint8List bytes, GeoKind kind) {
  final fields = {
    for (final field in _Fields(bytes).read()) field.number: field,
  };
  final valid = switch (kind) {
    GeoKind.geosite =>
      (fields[1] == null || fields[1]?.integer != null) &&
          (fields[1]?.integer ?? 0) <= 3 &&
          (fields[2]?.bytes?.isNotEmpty ?? false),
    GeoKind.geoip =>
      const {4, 16}.contains(fields[1]?.bytes?.length) &&
          (fields[2] == null || fields[2]?.integer != null) &&
          (fields[2]?.integer ?? 0) <= (fields[1]?.bytes?.length ?? 0) * 8,
  };
  if (!valid) {
    throw FormatException('Данные не соответствуют формату ${kind.title}.');
  }
}

typedef _Field = ({
  int number,
  int? integer,
  Uint8List? bytes,
  Uint8List encoded,
});

class _Fields {
  _Fields(this.data);
  final Uint8List data;
  int offset = 0;

  int _varint() {
    var result = 0;
    for (var shift = 0; shift < 63 && offset < data.length; shift += 7) {
      final byte = data[offset++];
      result |= (byte & 127) << shift;
      if (byte < 128) return result;
    }
    throw const FormatException('Повреждён protobuf в геобазе.');
  }

  Iterable<_Field> read() sync* {
    while (offset < data.length) {
      final start = offset;
      final key = _varint();
      int? integer;
      Uint8List? bytes;
      switch (key & 7) {
        case 0:
          integer = _varint();
        case 1:
          offset += 8;
        case 2:
          final length = _varint();
          if (length > data.length - offset) {
            throw const FormatException('Геобаза обрывается внутри записи.');
          }
          bytes = Uint8List.sublistView(data, offset, offset + length);
          offset += length;
        case 5:
          offset += 4;
        default:
          throw const FormatException('Неизвестный тип записи геобазы.');
      }
      if (key >> 3 == 0 || offset > data.length) {
        throw const FormatException('Повреждён protobuf в геобазе.');
      }
      yield (
        number: key >> 3,
        integer: integer,
        bytes: bytes,
        encoded: Uint8List.sublistView(data, start, offset),
      );
    }
  }
}

void _addField(BytesBuilder output, int number, List<int> data) {
  output.addByte(number << 3 | 2);
  var length = data.length;
  while (length >= 128) {
    output.addByte(length & 127 | 128);
    length >>= 7;
  }
  output.addByte(length);
  output.add(data);
}
