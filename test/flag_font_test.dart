import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vrout/graph.dart';

void main() {
  testWidgets('the color flag fills its 33 pixel tile', (tester) async {
    await tester.runAsync(() {
      final font = FontLoader('Vrout Flags')
        ..addFont(rootBundle.load('assets/fonts/VroutFlags.ttf'));
      return font.load();
    });
    final boundary = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: boundary,
              child: const SizedBox(
                width: 240,
                child: GraphNode(
                  height: 60,
                  icon: Icons.language_rounded,
                  title: 'Berlin',
                  subtitle: 'VLESS',
                  color: Colors.white,
                  tint: Colors.blue,
                  flag: '🇩🇪',
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final flag = tester
        .getRect(find.text('🇩🇪'))
        .shift(-tester.getTopLeft(find.byKey(boundary)));
    expect(flag.size, const Size(33, 33));
    final colors = await tester.runAsync(() async {
      final box =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage();
      final pixels = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final width = image.width;
      image.dispose();
      Color sample(int x, int y) {
        final i = ((flag.top.floor() + y) * width + flag.left.floor() + x) * 4;
        return Color.fromARGB(
          255,
          pixels.getUint8(i),
          pixels.getUint8(i + 1),
          pixels.getUint8(i + 2),
        );
      }

      return [sample(16, 2), sample(1, 16), sample(31, 16), sample(16, 31)];
    });
    expect(colors, hasLength(4));
    expect(colors![0].r, lessThan(.05));
    expect(colors.first.g, lessThan(.05));
    expect(colors.first.b, lessThan(.05));
    for (final color in colors.skip(1).take(2)) {
      expect(color.r, greaterThan(.6));
      expect(color.g, lessThan(.4));
      expect(color.b, lessThan(.4));
    }
    expect(colors.last.r, greaterThan(.6));
    expect(colors.last.g, greaterThan(.5));
    expect(colors.last.b, lessThan(.4));
  });
}
