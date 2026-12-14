import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vrout/windows_network.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the system proxy lease restores prior settings and respects external edits',
    () async {
      final dir = await Directory.systemTemp.createTemp('vrout-proxy-test-');
      addTearDown(() => dir.delete(recursive: true));
      final journal = File('${dir.path}/proxy.json');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final previous = <Object>[5, '', '', 'https://proxy.example/config.pac'];
      var actual = previous;
      messenger.setMockMethodCallHandler(WindowsNetwork.channel, (call) async {
        switch (call.method) {
          case 'getProxy':
            return actual;
          case 'setProxy':
            actual = (call.arguments as List).cast<Object>();
            return null;
          default:
            throw StateError('Unexpected method ${call.method}');
        }
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(WindowsNetwork.channel, null),
      );

      const windows = WindowsNetwork();
      await windows.enable(journal, 7890);
      expect(actual[1], '127.0.0.1:7890');
      await windows.disable(journal);
      expect(actual, previous);
      expect(await journal.exists(), isFalse);

      await windows.enable(journal, 7890);
      final external = <Object>[3, 'proxy.example:9080', '', ''];
      actual = external;
      await windows.disable(journal);
      expect(actual, external);
      expect(await journal.exists(), isFalse);
    },
    skip: !Platform.isWindows,
  );
}
