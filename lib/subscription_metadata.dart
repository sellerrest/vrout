import 'dart:convert';

class SubscriptionMetadata {
  const SubscriptionMetadata({
    this.title,
    this.description,
    this.usedBytes,
    this.totalBytes,
    this.expiresAt,
  });

  final String? title, description;
  final int? usedBytes, totalBytes;
  final DateTime? expiresAt;

  static const _title = 'profile-title';
  static const _announce = 'announce';
  static const _description = 'profile-description';
  static const _userinfo = 'subscription-userinfo';
  static final _directive = RegExp(
    r'^\s*#\s*(profile-title|announce|profile-description|subscription-userinfo)\s*:\s*(.*)$',
    caseSensitive: false,
  );
  static final _base64 = RegExp(r'^[A-Za-z0-9+/_-]+={0,2}$');
  static final _number = RegExp(r'^\d+$');

  factory SubscriptionMetadata.parse(
    String body, {
    Iterable<String> Function(String key)? headers,
  }) {
    final directives = <String, String>{};
    for (final content in [body, ?_decode(_withoutDirectives(body))]) {
      for (final line in const LineSplitter().convert(content)) {
        final match = _directive.firstMatch(line);
        if (match != null) {
          directives.putIfAbsent(match[1]!.toLowerCase(), () => match[2]!);
        }
      }
    }

    String? text(String key, {int limit = 2000, bool singleLine = false}) {
      for (final value in [
        ...?headers?.call(key).map(_headerText),
        ?directives[key],
      ]) {
        var decoded = value.trim();
        if (decoded.toLowerCase().startsWith('base64:')) {
          decoded = _decode(decoded.substring(7))?.trim() ?? '';
        }
        decoded = decoded.replaceAll(
          RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'),
          '',
        );
        if (singleLine) decoded = decoded.replaceAll(RegExp(r'\s+'), ' ');
        decoded = decoded.trim();
        if (decoded.isNotEmpty) {
          return String.fromCharCodes(decoded.runes.take(limit));
        }
      }
      return null;
    }

    final counters = <String, int>{};
    for (final value in [
      ?directives[_userinfo],
      ...?headers?.call(_userinfo),
    ]) {
      for (final field in value.split(';')) {
        final fields = field.split('=');
        if (fields.length != 2) continue;
        final input = fields.last.trim();
        final parsed = _number.hasMatch(input) ? int.tryParse(input) : null;
        if (parsed != null) {
          counters[fields.first.trim().toLowerCase()] = parsed;
        }
      }
    }
    final upload = counters['upload'];
    final download = counters['download'];
    const maxInt = 0x7fffffffffffffff;
    final used = (upload ?? 0) > maxInt - (download ?? 0)
        ? maxInt
        : (upload ?? 0) + (download ?? 0);
    final expiry = counters['expire'];
    return SubscriptionMetadata(
      title: text(_title, limit: 256, singleLine: true),
      description: text(_announce) ?? text(_description),
      usedBytes: upload == null && download == null ? null : used,
      totalBytes: counters['total'],
      expiresAt: expiry != null && expiry > 0 && expiry <= 253402300799
          ? DateTime.fromMillisecondsSinceEpoch(expiry * 1000, isUtc: true)
          : null,
    );
  }

  static String proxyPayload(String body) {
    final content = _withoutDirectives(body);
    final decoded = _decode(content);
    return decoded == null ? content : _withoutDirectives(decoded);
  }

  static String _withoutDirectives(String body) {
    final lines = body.split('\n');
    final filtered = lines
        .where((line) => !_directive.hasMatch(line.trimRight()))
        .toList();
    return filtered.length == lines.length ? body : filtered.join('\n');
  }

  static String _headerText(String value) {
    // HttpClient exposes response header bytes through Latin-1.
    if (value.codeUnits.every((unit) => unit <= 255)) {
      try {
        return utf8.decode(value.codeUnits);
      } on FormatException {
        return value;
      }
    }
    return value;
  }

  static String? _decode(String value) {
    final compact = value.replaceAll(RegExp(r'\s+'), '');
    if (!_base64.hasMatch(compact)) return null;
    try {
      return utf8.decode(base64.decode(base64.normalize(compact)));
    } on FormatException {
      return null;
    }
  }

  Map<String, dynamic> toJson() => {
    if (title != null) 'title': title,
    if (description != null) 'description': description,
    if (usedBytes != null) 'usedBytes': usedBytes,
    if (totalBytes != null) 'totalBytes': totalBytes,
    if (expiresAt != null) 'expiresAt': expiresAt!.toIso8601String(),
  };

  factory SubscriptionMetadata.fromJson(Map<String, dynamic> json) =>
      SubscriptionMetadata(
        title: json['title'] as String?,
        description: json['description'] as String?,
        usedBytes: json['usedBytes'] as int?,
        totalBytes: json['totalBytes'] as int?,
        expiresAt: DateTime.tryParse(json['expiresAt'] as String? ?? ''),
      );
}
