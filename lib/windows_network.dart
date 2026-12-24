import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class WindowsNetwork {
  const WindowsNetwork();

  static const channel = MethodChannel('vrout/windows');
  static Future<bool> elevated() async =>
      !Platform.isWindows ||
      await channel.invokeMethod<bool>('isElevated') == true;

  static Future<bool> relaunchElevated() async =>
      await channel.invokeMethod<bool>('launchElevated') == true;

  static Future<bool> elevateOnStartup({required bool reconnect}) async =>
      await channel.invokeMethod<bool>('elevateOnStartup', reconnect) == true;

  static Future<void> openUrl(String url) async {
    if (Platform.isWindows) {
      await channel.invokeMethod<void>('openUrl', url);
      return;
    }
    final result = await Process.run(
      Platform.isMacOS ? '/usr/bin/open' : 'xdg-open',
      [url],
    );
    if (result.exitCode != 0) {
      throw PlatformException(
        code: 'openUrl',
        message: result.stderr.toString(),
      );
    }
  }

  Future<void> recover(File journal) async {
    if (!Platform.isWindows || !await journal.exists()) return;
    final state =
        jsonDecode(await journal.readAsString()) as Map<String, dynamic>;
    if (state['pid'] == pid ||
        !((await channel.invokeMethod<bool>('processExists', state['pid'])) ??
            true)) {
      await restore(journal, state);
    }
  }

  Future<void> enable(File journal, int port) async {
    if (!Platform.isWindows) {
      throw UnsupportedError('System proxy requires Windows');
    }
    await recover(journal);
    final previous = await read();
    final expected = <Object>[
      3,
      '127.0.0.1:$port',
      'localhost;127.*;<local>',
      '',
    ];
    await journal.parent.create(recursive: true);
    // Reserve the settings before writing so another vrout process cannot replace this lease.
    await journal.create(exclusive: true);
    try {
      await journal.writeAsString(
        jsonEncode({'pid': pid, 'previous': previous, 'expected': expected}),
        flush: true,
      );
      await channel.invokeMethod<void>('setProxy', expected);
    } catch (_) {
      try {
        await channel.invokeMethod<void>('setProxy', previous);
        await journal.delete();
      } catch (_) {
        // Leave the snapshot for the next shutdown or launch.
      }
      rethrow;
    }
  }

  Future<void> disable(File journal) async {
    if (!Platform.isWindows || !await journal.exists()) return;
    final state =
        jsonDecode(await journal.readAsString()) as Map<String, dynamic>;
    if (state['pid'] == pid) await restore(journal, state);
  }

  Future<void> restore(File journal, Map<String, dynamic> state) async {
    final expected = (state['expected'] as List).cast<Object?>();
    final actual = await read();
    if (listEquals(actual, expected)) {
      await channel.invokeMethod<void>('setProxy', state['previous']);
    }
    await journal.delete();
  }

  Future<List<Object?>> read() async =>
      (await channel.invokeListMethod<Object?>('getProxy'))!;
}
