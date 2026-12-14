import 'dart:io';

import 'package:orbit/data/backup.dart';

import 'dart:ffi';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/data/store.dart';
import 'package:orbit/data/secure.dart';
import 'package:orbit/data/sync.dart';
import 'package:sqlite3/open.dart';

void main() {
  test('独立加密库含附件与草稿，锁定后可再次解锁', () async {
    final dir = Directory.systemTemp.createTempSync();
    final lib = Libraries(dir);
    addTearDown(() {
      lib.close();
      dir.deleteSync(recursive: true);
    });
    final pic = lib.current.attach('图.png', [1, 2, 3]);
    final id = lib.current.save({
      'date': '2026-01-01',
      'time': '12:00',
      'offset': 480,
      'body': '正文',
      'photos': [pic],
    });
    await lib.enter('test-vault-pass', copy: true);
    lib.current.keep('new', {'body': '未提交', 'photos': []});
    expect(lib.current.image(pic['hash']).lengthSync(), greaterThan(3));
    expect(File('${lib.current.root.path}/orbit.db').existsSync(), false);
    lib.lock();
    expect(lib.current.draft('new'), isNull);
    await lib.enter('test-vault-pass');
    expect(lib.current.get(id)!['body'], '正文');
    expect(lib.current.bytes(pic['hash']), [1, 2, 3]);
    expect(lib.current.draft('new')!['body'], '未提交');
  });
  if (Platform.isWindows) {
    open.overrideFor(
      OperatingSystem.windows,
      () => DynamicLibrary.open('winsqlite3.dll'),
    );
  }
  test('配对、断点、增量、并发与删除', () async {
    final dir = Directory.systemTemp.createTempSync();
    final a = Store(Directory('${dir.path}/a')),
        b = Store(Directory('${dir.path}/b'));
    addTearDown(() {
      a.close();
      b.close();
      dir.deleteSync(recursive: true);
    });
    final pic = a.attach('photo.png', List.generate(90000, (i) => i % 255));
    File('${b.image(pic['hash']).path}.receiving')
        .writeAsBytesSync(List.generate(500, (i) => i % 255));
    final base = {
      'date': '2026-01-02',
      'time': '05:00',
      'offset': 480,
      'body': '初稿',
    };
    final id = a.save({
      ...base,
      'photos': [pic],
    });
    final codes = <String>[];
    Future<bool> approve(String code, String peer) async {
      codes.add(code);
      return true;
    }

    Future<void> sync() async {
      final host = LinkSession(a, approve, (_) {});
      final client = LinkSession(b, approve, (_) {});
      late Future<void> join;
      await host.start(
        '',
        port: 0,
        ready: (p) {
          join = client.start('127.0.0.1', port: p);
        },
      );
      await join;
    }

    await sync();
    expect(codes.first, codes.last);
    expect(b.get(id), a.get(id));
    await sync();
    expect(codes.length, 2);
    a.save({...base, 'id': id, 'body': '甲'});
    b.save({...base, 'id': id, 'body': '乙'});
    await sync();
    await sync();
    expect(a.count(Filter()), 2);
    expect(a.list(Filter()), b.list(Filter()));
    a.trash(id, true);
    b.save({...base, 'id': id, 'body': '修改'});
    await sync();
    expect(a.count(Filter()..trash = true), 1);
    expect(a.count(Filter()), 2);
    expect(b.list(Filter()), a.list(Filter()));
  });
  test('有口令备份往返', () async {
    final data = Uint8List.fromList([1, 2, 3]);
    expect(
      await unlock(await protect(data, 'sample-password'), 'sample-password'),
      data,
    );
  }, timeout: const Timeout(Duration(minutes: 2)));
}
