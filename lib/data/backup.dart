import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'store.dart';
import 'vault.dart';

const maxBackup = 128 * 1024 * 1024;
void require(bool ok) {
  if (!ok) throw const FormatException('备份不完整、格式不支持或校验失败');
}

final _crcTable = List.generate(256, (i) {
  var x = i;
  for (var j = 0; j < 8; j++) {
    x = (x >> 1) ^ ((x & 1) == 1 ? 0xedb88320 : 0);
  }
  return x;
});
int _crc(List<int> b) {
  var c = 0xffffffff;
  for (final x in b) {
    c = (c >> 8) ^ _crcTable[(c ^ x) & 255];
  }
  return c ^ 0xffffffff;
}

Uint8List _word(int n) =>
    (ByteData(2)..setUint16(0, n, Endian.little)).buffer.asUint8List();
Uint8List _long(int n) =>
    (ByteData(4)..setUint32(0, n, Endian.little)).buffer.asUint8List();

// ZIP STORE only. Reject any header or directory field outside this exact profile.
class _Directory {
  final bytes = BytesBuilder(copy: false);
  int count = 0;
  Uint8List header(String name, Uint8List data, int offset) {
    final encoded = ascii.encode(name);
    final common = [
      ..._word(20),
      ..._word(0),
      ..._word(0),
      ..._word(0),
      ..._word(33),
      ..._long(_crc(data)),
      ..._long(data.length),
      ..._long(data.length),
      ..._word(encoded.length),
      ..._word(0),
    ];
    bytes.add([
      ..._long(0x02014b50),
      ..._word(20),
      ...common,
      ...List.filled(10, 0),
      ..._long(offset),
      ...encoded,
    ]);
    require(++count <= 20000);
    return Uint8List.fromList([..._long(0x04034b50), ...common, ...encoded]);
  }

  Uint8List finish(int offset) {
    final size = bytes.length;
    bytes.add([
      ..._long(0x06054b50),
      ..._long(0),
      ..._word(count),
      ..._word(count),
      ..._long(size),
      ..._long(offset),
      ..._word(0),
    ]);
    return bytes.takeBytes();
  }
}

Uint8List pack(Map<String, Uint8List> files) {
  final out = BytesBuilder(copy: false), dir = _Directory();
  files.forEach((name, data) {
    out.add(dir.header(name, data, out.length));
    out.add(data);
    require(out.length <= maxBackup);
  });
  out.add(dir.finish(out.length));
  require(out.length <= maxBackup);
  return out.takeBytes();
}

Map<String, Uint8List> unpack(Uint8List input) {
  require(input.length <= maxBackup && input.length >= 22);
  final view = ByteData.sublistView(input), dir = _Directory();
  final files = <String, Uint8List>{};
  int pos = 0;
  void check(Uint8List expected) {
    require(pos + expected.length <= input.length);
    for (final b in expected) {
      require(input[pos++] == b);
    }
  }

  while (pos + 30 <= input.length &&
      view.getUint32(pos, Endian.little) == 0x04034b50) {
    final size = view.getUint32(pos + 18, Endian.little),
        len = view.getUint16(pos + 26, Endian.little);
    final start = pos + 30 + len;
    require(len <= 80 && start + size <= input.length);
    final name = ascii.decode(Uint8List.sublistView(input, pos + 30, start));
    require(
      !files.containsKey(name) &&
          (name == 'manifest.json' ||
              name == 'data.json' ||
              RegExp(r'^images/[0-9a-f]{64}$').hasMatch(name)),
    );
    final bytes = Uint8List.sublistView(input, start, start + size);
    check(dir.header(name, bytes, pos));
    files[name] = bytes;
    pos += size;
  }
  check(dir.finish(pos));
  require(pos == input.length);
  return files;
}

String digest(List<int> b) => sha256.convert(b).toString();
Uint8List exportLibrary(Store s) {
  final files = <String, Uint8List>{};
  final rows = {for (final t in tables) t: s.rows('select * from $t')};
  files['data.json'] = utf8.encode(jsonEncode(rows));
  var total = files['data.json']!.length;
  for (final pic in rows['photos']!) {
    final hash = pic['hash'], key = 'images/$hash';
    if (files.containsKey(key)) continue;
    final file = s.image(hash);
    total += file.lengthSync();
    require(total <= maxBackup);
    final data = s.bytes(hash);
    require(digest(data) == hash && data.length == pic['bytes']);
    files[key] = data;
  }
  files['manifest.json'] = utf8.encode(
    jsonEncode({
      'format': 'Orbit',
      'version': 1,
      'sha256': files.map((k, v) => MapEntry(k, digest(v))),
    }),
  );
  return pack(files);
}

void _import(Store target, Uint8List bytes) {
  final files = unpack(bytes);
  final manifest = jsonDecode(utf8.decode(files.remove('manifest.json')!));
  require(manifest['format'] == 'Orbit' && manifest['version'] == 1);
  final hashes = manifest['sha256'] as Map;
  require(hashes.length == files.length);
  files.forEach((key, b) => require(hashes[key] == digest(b)));
  final rows = jsonDecode(utf8.decode(files.remove('data.json')!)) as RowData;
  require(rows.length == tables.length);
  final expected = <String>{};
  final ids = RegExp(r'^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$');
  target.transaction(() {
    for (final table in tables) {
      for (final r in rows[table] as List) {
        if (table == 'entries') {
          r['meta'] ??= '{}';
          require(jsonDecode(r['meta']) is Map);
          require(
            ids.hasMatch(r['id']) &&
                types.contains(r['kind']) &&
                day(wall(r)) == r['day'],
          );
          require(
            r['currency'] == null || currencies.containsKey(r['currency']),
          );
        }
        if (table == 'photos') {
          require(ids.hasMatch(r['id']));
          final key = 'images/${r['hash']}';
          final b = files[key]!;
          require(b.length == r['bytes'] && hashes[key] == r['hash']);
          if (expected.add(key)) {
            target.putBytes(r['hash'], b);
          }
        }
        target.insert(table, r);
        if (table == 'entries') target.touch(r['id']);
      }
    }
    require(
      files.length == expected.length &&
          target.rows('pragma foreign_key_check').isEmpty,
    );
    require(
      target.db.select('pragma integrity_check').first.values.first == 'ok',
    );
  });
}

class Libraries {
  final Directory home;
  late final Database prefs;
  late Store current;
  bool demo = false;
  Libraries(this.home) {
    home.createSync(recursive: true);
    prefs = sqlite3.open(p.join(home.path, 'libraries.db'));
    prefs.execute(
      "create table if not exists libraries(id text primary key,active integer,created integer);insert or ignore into libraries select 'personal',1,0 where not exists(select 1 from libraries)",
    );
    current = Store(folder(active));
  }
  Directory folder(String id) => Directory(p.join(home.path, id));
  String get active =>
      prefs.select('select id from libraries where active=1').first['id'];
  List<String> get others => prefs
      .select('select id from libraries where active=0 order by created desc')
      .map((r) => r['id'] as String)
      .toList();
  void _switch(Store next, bool sample) {
    final old = current;
    current = next;
    demo = sample;
    old.close();
  }

  bool get hasVault =>
      File(p.join(folder('vault').path, 'library.enc')).existsSync();
  Future<void> enter(String password, {bool copy = false}) async {
    final dir = folder('vault');
    if (copy && hasVault) throw const FormatException();
    final data = copy ? exportLibrary(current) : null;
    final next = Store(dir, vault: await Vault.open(dir, password));
    try {
      if (data != null) _import(next, data);
      _switch(next, false);
    } catch (_) {
      next.close();
      rethrow;
    }
  }

  void lock() => _switch(Store(folder(active)), false);
  void toggleDemo() => _switch(Store(folder(demo ? active : 'demo')), !demo);
  void _activate(String id, Store next) {
    prefs.execute('begin immediate');
    try {
      prefs.execute('insert or ignore into libraries values(?,0,?)', [
        id,
        DateTime.now().millisecondsSinceEpoch,
      ]);
      prefs.execute('update libraries set active=(id=?)', [id]);
      prefs.execute('commit');
    } catch (_) {
      prefs.execute('rollback');
      rethrow;
    }
    _switch(next, false);
  }

  void revert(String id) {
    require(others.contains(id) && !demo);
    require(File(p.join(folder(id).path, 'orbit.db')).existsSync());
    _activate(id, Store(folder(id)));
  }

  void restore(Uint8List bytes) {
    require(!demo);
    final id = uid(), dir = folder(id);
    dir.createSync();
    Store? next;
    try {
      next = Store(dir);
      _import(next, bytes);
      _activate(id, next);
    } catch (_) {
      if (active != id) {
        next?.close();
        dir.deleteSync(recursive: true);
      }
      rethrow;
    }
  }

  void close() {
    current.close();
    prefs.dispose();
  }
}
