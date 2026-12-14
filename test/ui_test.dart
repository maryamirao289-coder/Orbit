import 'dart:ffi' show DynamicLibrary;
import 'dart:io';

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
  for (final size in [
    const Size(360, 800),
    const Size(412, 915),
    const Size(900, 650),
    const Size(1440, 900),
  ]) {
    testWidgets('记录、检索和详情 $size', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      if (size.width == 412 || size.width == 900) {
        t.platformDispatcher.textScaleFactorTestValue = 1.4;
      }
      final dir = Directory.systemTemp.createTempSync('orbit-test');
      final libs = Libraries(dir);
      addTearDown(() {
        t.platformDispatcher.clearTextScaleFactorTestValue();
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        libs.close();
        dir.deleteSync(recursive: true);
      });
      await t.pumpWidget(
        ProviderScope(
          overrides: [libraries.overrideWithValue(libs)],
          child: const Orbit(),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('记下第一件事'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('body')), '检查 FDCAN 通信 🏁');
      await t.pumpAndSettle();
      expect(libs.current.draft('new')!['body'], contains('FDCAN'));
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      expect(libs.current.count(Filter()), 1);
      await t.tap(find.text('记忆').last);
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'fdcan');
      await t.pumpAndSettle();
      await t.tap(find.textContaining('检查 FDCAN').first);
      await t.pumpAndSettle();
      expect(find.text('编辑'), findsOneWidget);
      await t.tap(find.text('编辑'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('body')), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('body')), 'FDCAN 第二版');
      await t.pumpAndSettle();
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      expect(libs.current.list(Filter()).single['version'], 2);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('一万条记录滚动跨页', (t) async {
    final dir = Directory.systemTemp.createTempSync('orbit-scroll');
    final libs = Libraries(dir);
    addTearDown(() {
      libs.close();
      dir.deleteSync(recursive: true);
    });
    final s = libs.current;
    s.transaction(() {
      for (var i = 0; i < 10000; i++) {
        s.save({
          'date': '2026-01-01',
          'time': hm(DateTime.utc(2026, 1, 1, 0, i % 1440)),
          'offset': 480,
          'body': '测试内容 $i',
        }, batch: true);
      }
    });
    final target = s.list(Filter(), offset: 65, limit: 1).first['body'];
    await t.pumpWidget(
      ProviderScope(
        overrides: [libraries.overrideWithValue(libs)],
        child: const Orbit(),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('时间轴'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text(target),
      350,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
      maxScrolls: 40,
    );
    await t.pumpAndSettle();
    expect(find.text(target), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
