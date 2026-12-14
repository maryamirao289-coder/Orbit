import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/data/backup.dart';
import 'package:sqlite3/open.dart';

void main() {
  if (Platform.isWindows) {
    open.overrideFor(
      OperatingSystem.windows,
      () => DynamicLibrary.open('winsqlite3.dll'),
    );
  }
  late Directory dir;
  late Libraries libs;
  late Store s;
  final base = {'date': '2026-12-01', 'time': '00:15', 'offset': 540};
  setUp(() {
    dir = Directory.systemTemp.createTempSync('轨迹_');
    libs = Libraries(dir);
    s = libs.current;
  });
  tearDown(() {
    libs.close();
    dir.deleteSync(recursive: true);
  });
  test('金额只用整数，拒绝非正数和多余小数', () {
    expect(minor('16.50', 'CNY'), 1650);
    expect(minor('16.5', 'CNY'), 1650);
    expect(minor('1200', 'JPY'), 1200);
    for (final v in ['0', '-1', '1.0', '1e2', 'NaN', '']) {
      expect(minor(v, 'JPY'), isNull);
    }
    expect(money(7, 'CNY'), '0.07');
    expect(zone(-210), '-03:30');
  });
  test('草稿、中文、交集搜索、移动日期、回收站与哈希共用', () {
    final source = File('${dir.path}/测试.png')..writeAsBytesSync([1, 2, 3]);
    final pic = s.attach('测试.png', source.readAsBytesSync());
    source.deleteSync();
    final note = {
      ...base,
      'title': '达妙电机调试',
      'body': "检查 FDCAN 通信\n    100%_ ' 🚅",
      'tags': 'Robocon robocon，电机',
      'place': '实验室',
      'project': 'R1',
      'star': 1,
      'photos': [pic],
      'kind': '技术笔记',
    };
    s.keep('new', note);
    libs.close();
    libs = Libraries(dir);
    s = libs.current;
    expect(s.count(Filter()), 0);
    final id = s.save(s.draft('new')!);
    expect(s.draft('new'), isNull);
    expect(s.get(id)!['body'], note['body']);
    expect(s.rows('select * from labels').length, 2);
    final a = Filter()
      ..query = "fdcan 实验室 %_ '"
      ..project = 'R1'
      ..tag = 'ROBOCON'
      ..kind = '技术笔记'
      ..starred = true;
    expect(s.list(a).single['id'], id);
    expect(s.count(Filter()..query = 'R1 ROBocon 达妙'), 1);
    expect(s.count(Filter()..query = '%a'), 0);
    expect(s.count(Filter()..query = '_x'), 0);
    s.save({...note, 'id': id, 'date': '2026-11-30'});
    expect(s.count(Filter()..date = '2026-12-01'), 0);
    expect(s.places().single['recent'], '2026-11-30');
    s.trash(id, true);
    expect(s.count(a), 0);
    expect(s.places(), isEmpty);
    s.trash(id, false);
    expect(s.count(a), 1);
    final second = s.save({
      ...base,
      'photos': [
        s.attach('图.png', [1, 2, 3]),
      ],
    });
    s.trash(id, true);
    s.purge(id);
    expect(s.image(pic['hash']).existsSync(), true);
    s.trash(second, true);
    s.purge(second);
    expect(s.image(pic['hash']).existsSync(), false);
  });
  test('跨日、多币种、备份回退与损坏包隔离', () {
    final id = s.save({
      ...base,
      'kind': '支出',
      'price': '1200',
      'currency': 'JPY',
      'tags': 'a b',
      'photos': [
        s.attach('a.png', [1]),
        s.attach('b.png', [2]),
      ],
      'project': '旅行',
    });
    s.save({...base, 'kind': '支出', 'price': '16.50'});
    expect(
      DateTime.fromMillisecondsSinceEpoch(s.get(id)!['utc'], isUtc: true).day,
      30,
    );
    expect(
      s.spending('2026-12').map((r) => r['total']),
      unorderedEquals([1200, 1650]),
    );
    final data = exportLibrary(s);
    final original = libs.active;
    final files = unpack(data);
    for (final bad in [
      Uint8List.fromList(data)..[32] ^= 1,
      Uint8List.sublistView(data, 0, data.length - 1),
      pack({...files, '../bad': Uint8List(0)}),
      pack({
        ...files,
        'manifest.json': utf8.encode('{"version":2,"format":"Orbit"}'),
      }),
      pack({...files, 'data.json': utf8.encode('{}')}),
      Uint8List.fromList(data)..[data.length - 30] ^= 10,
    ]) {
      expect(() => libs.restore(bad), throwsA(anything));
      expect(libs.active, original);
      expect(s.count(Filter()), 2);
    }
    final before = s.get(id);
    libs.restore(data);
    s = libs.current;
    expect(libs.active, isNot(original));
    expect(s.get(id), before);
    for (final pic in before!['photos']) {
      expect(digest(s.image(pic['hash']).readAsBytesSync()), pic['hash']);
    }
    libs.revert(original);
    expect(libs.active, original);
    libs.toggleDemo();
    expect(libs.current.count(Filter()), 0);
    libs.toggleDemo();
    expect(libs.current.count(Filter()), 2);
  });
  test('一万条分页和交集查询', () {
    final watch = Stopwatch()..start();
    s.transaction(() {
      for (int i = 0; i < 10000; i++) {
        s.save({...base, 'body': '实验室 FDCAN $i 🏁'}, batch: true);
      }
    });
    final write = watch.elapsedMilliseconds;
    watch.reset();
    final page = s.list(Filter());
    final second = s.list(Filter(), offset: 40);
    expect({...page, ...second}.map((e) => e['id']).toSet().length, 80);
    final pages = watch.elapsedMilliseconds;
    watch.reset();
    expect(s.list(Filter()..query = 'fdcan 实验室 9999').length, 1);
    printOnFailure('写入 $write ms');
    // ignore: avoid_print
    print(
      '10k: insert $write ms, 2 pages $pages ms, search ${watch.elapsedMilliseconds} ms',
    );
  });
}
