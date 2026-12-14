import 'dart:ffi' show DynamicLibrary;
import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/main.dart';
import 'package:sqlite3/open.dart';
import 'package:image/image.dart' as im;

void main() {
  if (Platform.isWindows) {
    open.overrideFor(
      OperatingSystem.windows,
      () => DynamicLibrary.open('winsqlite3.dll'),
    );
  }
  test('GPX 段不连线、重叠去重、本地问答证据、图文素材', () {
    final tracks = gpx(
      utf8.encode(
        '<gpx><trk><trkseg><trkpt lat="35" lon="139"/></trkseg><trkseg><trkpt lat="36" lon="138"/></trkseg></trk></gpx>',
      ),
    );
    expect(tracks.length, 2);
    expect(tracks.first.first.dx, 139);
    expect(unionSeconds([(10, 40), (20, 50), (80, 90)]), 50);
    final dir = Directory.systemTemp.createTempSync();
    final s = Store(dir);
    addTearDown(() {
      s.close();
      dir.deleteSync(recursive: true);
    });
    final id = s.save({
      'date': '2026-03-20',
      'time': '12:30',
      'offset': 480,
      'title': 'ST-LINK 连接失败',
      'body': '重新选择正确的调试器。',
    });
    expect(evidence(s, '上次 ST-LINK 连接失败是怎么解决的？').single['id'], id);
    s.trash(id, true);
    expect(evidence(s, 'ST-LINK'), isEmpty);
    final bytes = im.encodePng(im.Image(width: 8, height: 8));
    expect(im.decodeJpg(cleanPicture(bytes, 64))!.width, 64);
    expect(im.decodeGif(animation([bytes, bytes]))!.numFrames, 2);
  });
  testWidgets('年度报告和离线地图可打开', (t) async {
    final dir = Directory.systemTemp.createTempSync();
    final s = Store(dir);
    addTearDown(() {
      s.close();
      dir.deleteSync(recursive: true);
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 800);
    s.save({
      'date': day(s.now()),
      'time': '12:00',
      'offset': 480,
      'title': '车站',
      'lat': 31.0,
      'lon': 121.0,
      'place': '车站',
      'star': 1,
    });
    await t.pumpWidget(MaterialApp(home: YearBook(s)));
    await t.pumpAndSettle();
    expect(find.text('导出图文 · 1'), findsOneWidget);
    await t.pumpWidget(MaterialApp(home: Atlas(s)));
    await t.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pumpAndSettle();
    expect(find.text('离线世界'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
}
