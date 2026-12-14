import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

class RequestEntry {
  const RequestEntry({
    required this.origin,
    required this.target,
    required this.outbound,
    this.upload,
    this.download,
    this.endpoint = '',
  });
  final String origin, target, outbound, endpoint;
  final int? upload, download;

  factory RequestEntry.fromConnection(Map<String, dynamic> connection) {
    final data = connection['metadata'] as Map? ?? {};
    final origin = _address(data['sourceIP'], data['sourcePort']);
    final target = _address(
      data['host']?.toString().isNotEmpty == true
          ? data['host']
          : data['destinationIP'],
      data['destinationPort'],
    );
    final chains = connection['chains'] as List?;
    final process = data['process']?.toString();
    return RequestEntry(
      origin: process != null && process.isNotEmpty ? process : origin,
      endpoint: origin,
      target: target,
      outbound: chains?.firstOrNull?.toString() ?? '—',
      upload: (connection['upload'] as num?)?.toInt(),
      download: (connection['download'] as num?)?.toInt(),
    );
  }

  static String _address(Object? host, Object? port) {
    final address = host?.toString() ?? '';
    if (address.isEmpty) return '—';
    if (port == null || '$port'.isEmpty || '$port' == '0') return address;
    return address.contains(':') && !address.startsWith('[')
        ? '[$address]:$port'
        : '$address:$port';
  }
}

class RateHistory {
  final samples = Queue<int>();
  int rate = 0;
  int peak = 0;
  int total = 0;

  void add(int current, int bytes) {
    rate = current;
    peak = math.max(peak, current);
    total = bytes;
    samples.add(current);
    if (samples.length > 60) samples.removeFirst();
  }

  void reset() {
    rate = peak = total = 0;
    samples.clear();
  }
}

class MihomoStats extends ChangeNotifier {
  final up = RateHistory();
  final down = RateHistory();
  final recent = Queue<RequestEntry>();
  final dns = Queue<RequestEntry>();
  List<RequestEntry> active = [];
  final _lastTransfers = <String, RequestEntry>{};
  final _sockets = <WebSocket>{};
  int _generation = 0;
  Timer? _refresh;
  bool connected = false;
  int? memory;
  int recentCount = 0;
  int dnsCount = 0;
  int get appMemory => ProcessInfo.currentRss;

  void attach(int port, String secret) {
    detach();
    up.reset();
    down.reset();
    recent.clear();
    dns.clear();
    _lastTransfers.clear();
    recentCount = dnsCount = 0;
    connected = true;
    final generation = _generation;
    final endpoints = <String, void Function(Map<String, dynamic>)>{
      '/traffic': _traffic,
      '/memory': (data) => memory = (data['inuse'] as num?)?.toInt(),
      '/connections?interval=500': _connections,
      '/logs?level=debug': _log,
    };
    for (final endpoint in endpoints.entries) {
      unawaited(
        _listen(port, secret, endpoint.key, generation, endpoint.value),
      );
    }
    notifyListeners();
  }

  void detach() {
    _generation++;
    for (final socket in _sockets) {
      unawaited(socket.close().then<void>((_) {}, onError: (Object _) {}));
    }
    _sockets.clear();
    _refresh?.cancel();
    _refresh = null;
    connected = false;
    active = [];
    memory = null;
    up.rate = down.rate = 0;
    notifyListeners();
  }

  Future<void> _listen(
    int port,
    String secret,
    String path,
    int generation,
    void Function(Map<String, dynamic>) receive,
  ) async {
    while (_generation == generation) {
      WebSocket? socket;
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 2);
      try {
        socket = await WebSocket.connect(
          'ws://127.0.0.1:$port$path',
          headers: {HttpHeaders.authorizationHeader: 'Bearer $secret'},
          customClient: client,
        );
        if (_generation != generation) return;
        _sockets.add(socket);
        await for (final message in socket) {
          if (_generation != generation) break;
          if (message is! String) continue;
          final packet = jsonDecode(message);
          if (packet is! Map<String, dynamic>) continue;
          receive(packet);
          _refresh ??= Timer(const Duration(milliseconds: 240), () {
            _refresh = null;
            if (_generation == generation) notifyListeners();
          });
        }
      } catch (_) {
        // Each stream reconnects independently while this core session is active.
      } finally {
        if (socket != null) {
          _sockets.remove(socket);
          unawaited(socket.close().then<void>((_) {}, onError: (Object _) {}));
        }
        client.close(force: true);
      }
      if (_generation != generation) break;
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }

  void _traffic(Map<String, dynamic> packet) {
    int number(String key) => (packet[key] as num?)?.toInt() ?? 0;
    up.add(number('up'), number('upTotal'));
    down.add(number('down'), number('downTotal'));
  }

  void _connections(Map<String, dynamic> packet) {
    active = [
      for (final raw in (packet['connections'] as List? ?? []))
        if (raw is Map<String, dynamic>) RequestEntry.fromConnection(raw),
    ];
    for (final entry in active) {
      final key = _transferKey(entry.endpoint, entry.target);
      _lastTransfers.remove(key);
      _lastTransfers[key] = entry;
    }
    while (_lastTransfers.length > 600) {
      _lastTransfers.remove(_lastTransfers.keys.first);
    }
  }

  static final _connection = RegExp(
    r'^\[(TCP|UDP)\] (.+?) --> (\S+)(?: .*?)? using (.+)$',
  );
  static final _failed = RegExp(
    r'^\[(TCP|UDP)\] dial (.+?)(?: \(match .*?\))? (\S+?(?:\s*\([^)]*\))?) --> (\S+) error:',
  );
  static final _process = RegExp(r'^([^ (]+)\s*(?:\((.+)\))?$');
  static final _dns = RegExp(r'^\[DNS\] resolve (\S+) (\S+) from (.+)$');
  static final _dnsCache = RegExp(r'^\[DNS\] cache hit (\S+) -->');

  void _log(Map<String, dynamic> packet) {
    final line = packet['payload'] as String? ?? '';
    final match = _connection.firstMatch(line);
    final failed = _failed.firstMatch(line);
    if (match != null || failed != null) {
      final source = match?.group(2) ?? failed!.group(3)!;
      final target = match?.group(3) ?? failed!.group(4)!;
      final outbound = match?.group(4) ?? failed!.group(2)!;
      final process = _process.firstMatch(source);
      recentCount++;
      _record(
        recent,
        RequestEntry(
          origin: process?.group(2) ?? source,
          target: target,
          outbound: outbound,
          endpoint: process?.group(1) ?? source,
        ),
      );
      return;
    }
    final query = _dns.firstMatch(line);
    final cache = _dnsCache.firstMatch(line);
    if (query == null && cache == null) return;
    dnsCount++;
    _record(
      dns,
      RequestEntry(
        origin: query?.group(2) ?? 'Кэш',
        target: query?.group(1) ?? cache!.group(1)!,
        outbound: query?.group(3) ?? 'Локальный кэш',
      ),
    );
  }

  void _record(Queue<RequestEntry> list, RequestEntry entry) {
    list.addFirst(entry);
    if (list.length > 300) list.removeLast();
  }

  static String _transferKey(String origin, String target) =>
      '$origin\n$target';

  RequestEntry withTransfer(RequestEntry log) {
    final transfer = _lastTransfers[_transferKey(log.endpoint, log.target)];
    if (transfer == null) return log;
    return RequestEntry(
      origin: transfer.origin,
      target: log.target,
      outbound: transfer.outbound,
      upload: transfer.upload,
      download: transfer.download,
    );
  }
}
