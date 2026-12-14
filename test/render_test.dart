import 'dart:io';
import 'dart:ui' as ui;
import 'dart:ffi' show DynamicLibrary;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit/data/backup.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/main.dart';
import 'package:sqlite3/open.dart';

void main() {
  if (Platform.isWindows) {
    open.overrideFor(
      OperatingSystem.windows,
      () => DynamicLibrary.open('winsqlite3.dll'),
    );
  }
  testWidgets('独立演示空间及四种布局渲染', (t) async {
    final dir = Directory.systemTemp.createTempSync('orbit-render');
    final lib = Libraries(dir);
    final key = GlobalKey();
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
      lib.close();
      dir.deleteSync(recursive: true);
    });
    const shots = bool.fromEnvironment('SHOTS');
    if (shots) {
      await t.runAsync(() async {
        for (final family in ['Roboto', 'Microsoft YaHei UI', 'Ahem']) {
          await (FontLoader(family)..addFont(
                Future.value(
                  ByteData.sublistView(
                    File('C:/Windows/Fonts/msyh.ttc').readAsBytesSync(),
                  ),
                ),
              ))
              .load();
        }
        await (FontLoader(
          'MaterialIcons',
        )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
    }
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1440, 900);
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ProviderScope(
          overrides: [libraries.overrideWithValue(lib)],
          child: const Orbit(),
        ),
      ),
    );
    await t.pumpAndSettle();
    Future<void> capture(String name) async {
      final frame =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      await t.runAsync(() async {
        final image = await frame.toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        Directory('build/screens').createSync(recursive: true);
        File('build/screens/$name.png')
            .writeAsBytesSync(data!.buffer.asUint8List());
        image.dispose();
      });
    }

    if (shots) {
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 180));
      });
      await t.pumpAndSettle();
      await capture('welcome');
    }
    await t.tap(find.text('看看独立演示空间'));
    await t.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pumpAndSettle();
    expect(lib.demo, true);
    expect(lib.current.count(Filter()), 5);
    for (final size in [
      const Size(1440, 900),
      const Size(900, 650),
      const Size(412, 915),
      const Size(360, 800),
    ]) {
      t.view.physicalSize = size;
      await t.pumpAndSettle();
      if (shots) {
        for (int i = 0; i < 6; i++) {
          await t.runAsync(() async {
            await Future<void>.delayed(const Duration(milliseconds: 100));
          });
          await t.pumpAndSettle();
        }
        await capture(size.width.toInt().toString());
      }
      expect(t.takeException(), isNull);
    }
    await t.tap(find.text('退出演示'));
    await t.pumpAndSettle();
    expect(lib.demo, false);
    expect(lib.current.count(Filter()), 0);
    if (shots) await capture('welcome-mobile');
    await t.pumpWidget(const SizedBox());
  });
}
