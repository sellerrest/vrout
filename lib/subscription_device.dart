import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

import 'windows_network.dart';
import 'versions.dart';

class SubscriptionDevice {
  static Future<Map<String, String>> headers(Directory storage) async {
    List<String>? native;
    if (Platform.isWindows) {
      try {
        native = await WindowsNetwork.channel.invokeListMethod<String>(
          'subscriptionDevice',
        );
      } on MissingPluginException {
        // Tests and hosts without the Windows runner still have a persisted device ID.
      }
    }
    final machine = native?.firstOrNull?.trim().toLowerCase() ?? '';
    final identity = machine.isEmpty ? await _installationId(storage) : machine;
    final hwid = sha256
        .convert(utf8.encode('vrout-device-v1:$identity'))
        .toString();
    final name = Platform.localHostname;
    final hardware = (native?.skip(1) ?? const <String>[])
        .where((part) => part.trim().isNotEmpty)
        .join(' ');
    return {
      'x-hwid': hwid,
      'x-device-name': _headerValue(name),
      'x-device-model': _headerValue(hardware.isEmpty ? name : hardware),
      'x-device-os': Platform.isWindows
          ? 'Windows'
          : _headerValue(Platform.operatingSystem),
      'x-ver-os': _headerValue(Platform.operatingSystemVersion),
      'x-device-locale': _headerValue(Platform.localeName),
      'x-device-arch': Abi.current().toString().split('_').last,
      'x-app-version': vroutVersion,
    };
  }

  static String _headerValue(String raw) {
    final printable = raw.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '').trim();
    final value = String.fromCharCodes(printable.runes.take(96));
    return RegExp(r'[^\x20-\x7e]').hasMatch(value)
        ? Uri.encodeComponent(value)
        : value;
  }

  static Future<String> _installationId(Directory storage) async {
    await storage.create(recursive: true);
    final file = File('${storage.path}/subscription-device-id');
    final handle = await file.open(mode: FileMode.append);
    try {
      await handle.lock(FileLock.blockingExclusive);
      if (await handle.length() == 64) {
        await handle.setPosition(0);
        final saved = ascii.decode(await handle.read(64), allowInvalid: true);
        if (RegExp(r'^[0-9a-f]{64}$').hasMatch(saved)) return saved;
      }
      final random = Random.secure();
      final id = List.generate(
        32,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      await handle.truncate(0);
      await handle.setPosition(0);
      await handle.writeString(id, encoding: ascii);
      await handle.flush();
      return id;
    } finally {
      await handle.close();
    }
  }
}
