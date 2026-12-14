import 'dart:convert';
import 'dart:typed_data';

import 'vault.dart';

import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

typedef RowData = Map<String, dynamic>;
const types = ['随记', '日记', '技术笔记', '旅行', '支出'];
const currencies = {
  'CNY': 2,
  'JPY': 0,
  'USD': 2,
  'EUR': 2,
  'GBP': 2,
  'HKD': 2,
  'KRW': 0,
  'TWD': 2,
  'AUD': 2,
  'CAD': 2,
  'SGD': 2,
  'THB': 2,
  'CHF': 2,
  'INR': 2,
  'VND': 0,
};
String uid() => const Uuid().v4();
String day(DateTime d) => d.toIso8601String().substring(0, 10);
String hm(DateTime d) => d.toIso8601String().substring(11, 16);
String zone(int m) =>
    '${m < 0 ? "-" : "+"}${(m.abs() ~/ 60).toString().padLeft(2, "0")}:${(m.abs() % 60).toString().padLeft(2, "0")}';
DateTime wall(RowData e) => DateTime.fromMillisecondsSinceEpoch(
  e['utc'],
  isUtc: true,
).add(Duration(minutes: e['offset']));
int? minor(String s, String currency) {
  final n = currencies[currency]!;
  final a = s.trim().split('.');
  if (a.length > 2 ||
      a.first.length > 12 ||
      a.any((v) => !RegExp(r'^[0-9]+$').hasMatch(v)) ||
      a.length == 2 && a.last.length > n) {
    return null;
  }
  final value = int.tryParse(
    a.first + (a.length == 1 ? '' : a.last).padRight(n, '0'),
  );
  return value != null && value > 0 ? value : null;
}

String money(int amount, String currency) {
  final n = currencies[currency]!;
  final s = amount.toString().padLeft(n + 1, '0');
  return n == 0
      ? s
      : '${s.substring(0, s.length - n)}.${s.substring(s.length - n)}';
}

List<String> normalize(String s) {
  final seen = <String>{};
  return s
      .split(RegExp(r'[\s,，#、]+'))
      .where((v) => v.isNotEmpty && seen.add(v.toLowerCase()))
      .toList();
}

class Filter {
  String query = '',
      date = '',
      kind = '',
      tag = '',
      project = '',
      place = '',
      city = '',
      country = '',
      month = '',
      currency = '',
      anniversary = '',
      before = '';
  bool starred = false, trash = false;
  List<Object?> args = [];
  String sql() {
    args = [];
    final parts = [trash ? 'deleted is not null' : 'deleted is null'];
    void add(String clause, Object arg) {
      parts.add(clause);
      args.add(arg);
    }

    for (final item in {
      'day': date,
      'kind': kind,
      'project': project,
      'place': place,
      'city': city,
      'country': country,
      'currency': currency,
    }.entries) {
      if (item.value.isNotEmpty) add('e.${item.key}=?', item.value);
    }
    if (place != '' && city == '') parts.add("city=''");
    if ((place != '' || city != '') && country == '') parts.add("country=''");
    if (starred) parts.add('star=1');
    if (month != '') add('substr(day,1,7)=?', month);
    if (anniversary != '') add('substr(day,6)=?', anniversary);
    if (before != '') add('day<?', before);
    if (tag != '') {
      add(
        'exists(select 1 from labels where eid=e.id and norm=?)',
        tag.toLowerCase(),
      );
    }
    for (final word
        in query
            .toLowerCase()
            .split(RegExp(r'\s+'))
            .where((w) => w.isNotEmpty)) {
      add('instr(search,?)>0', word);
    }
    return parts.join(' and ');
  }
}

const tables = ['projects', 'entries', 'labels', 'photos'];
const schema = '''
create table projects(name text primary key not null, archived integer not null default 0 check(archived in (0,1))) strict;
create table entries(
 id text primary key, kind text not null,title text not null,body text not null,
 utc integer not null, endUtc integer, offset integer not null check(offset between -720 and 840),day text not null,
 created integer not null,updated integer not null,deleted integer,version integer not null check(version>0),source text not null,
 star integer not null check(star in (0,1)),place text not null,city text not null,country text not null,
 lat real check(lat between -90 and 90),lon real check(lon between -180 and 180),crs text not null,
 project text references projects(name),amount integer,currency text,category text not null,search text not null,
 check((lat is null)=(lon is null)),check((kind='支出' and amount is not null and amount>0 and currency is not null) or (kind!='支出' and amount is null and currency is null))
 ) strict;
create index chronological on entries(deleted,utc desc,id desc);
create index byDay on entries(day,deleted);
create index byPlace on entries(place,city,country);
create table labels(eid text references entries(id) on delete cascade,norm text,name text not null,primary key(eid,norm)) strict;
create index byLabel on labels(norm,eid);
create table photos(id text primary key,eid text not null references entries(id) on delete cascade,name text not null,mime text not null,bytes integer not null check(bytes>0),hash text not null,position integer not null,unique(eid,position)) strict;
create index byHash on photos(hash);
create table drafts(slot text primary key, json text not null) strict;
pragma user_version=1;
''';

class Store {
  final Directory root;
  late final Database db;
  final DateTime Function() now;
  final Vault? vault;
  bool ready = false;
  bool inTransaction = false;
  static const durable = [
    ...tables,
    'drafts',
    'heads',
    'peers',
    'ack',
    'options',
  ];
  void persist() {
    if (vault != null && ready) {
      vault!.write({
        for (final table in durable) table: rows('select * from $table'),
      });
    }
  }

  void execute(String sql, [List<Object?> args = const []]) {
    if (vault == null || inTransaction) {
      db.execute(sql, args);
    } else {
      transaction(() => db.execute(sql, args));
    }
  }

  Store(this.root, {this.now = DateTime.now, this.vault}) {
    root.createSync(recursive: true);
    db = vault == null
        ? sqlite3.open(p.join(root.path, 'orbit.db'))
        : sqlite3.openInMemory();
    try {
      db.execute('pragma foreign_keys=on;pragma busy_timeout=3000;');
      switch (db.userVersion) {
        case 0:
          transaction(() => db.execute(schema));
        case 1:
        case 2:
        case 3:
          break;
        default:
          throw const FormatException('未知数据库版本');
      }
      if (db.userVersion == 1) {
        transaction(() {
          db.execute('''
 create table heads(id text primary key, op text not null, parents text not null) strict;
 create table peers(peer text primary key,last integer) strict;
 create table ack(peer text,id text,op text,primary key(peer,id)) strict;
 create table options(name text primary key,value text not null) strict;
 pragma user_version=2;
 ''');
          for (final row in rows('select id from entries')) {
            touch(row['id']);
          }
        });
      }
      if (db.userVersion == 2) {
        transaction(
          () => db.execute(
            "alter table entries add column meta text not null default '{}';pragma user_version=3;",
          ),
        );
      }
      if (vault != null) {
        db.execute('pragma temp_store=memory');
        final data = vault!.read();
        if (data != null) {
          transaction(() {
            for (final t in durable) {
              for (final r in data[t]) {
                insert(t, r);
              }
            }
          });
        }
        ready = true;
        if (data == null) persist();
      }
      collect();
    } catch (_) {
      db.dispose();
      vault?.close();
      rethrow;
    }
  }
  T transaction<T>(T Function() work) {
    db.execute('begin immediate');
    inTransaction = true;
    try {
      final value = work();
      persist();
      db.execute('commit');
      return value;
    } catch (_) {
      db.execute('rollback');
      rethrow;
    } finally {
      inTransaction = false;
    }
  }

  List<RowData> rows(String sql, [List<Object?> args = const []]) =>
      db.select(sql, args).map((e) => Map<String, dynamic>.from(e)).toList();
  List<RowData> list(Filter f, {int limit = 40, int offset = 0}) => rows(
    '''select e.*,(select hash from photos where eid=e.id and mime like 'image/%' order by position limit 1) cover,
 (select group_concat(name,'  ·  ') from labels where eid=e.id) tags
 from entries e where ${f.sql()} order by utc desc,id desc limit ? offset ?''',
    [...f.args, limit, offset],
  );
  int count(Filter f) =>
      db
              .select('select count(*) from entries e where ${f.sql()}', f.args)
              .first
              .values
              .first
          as int;
  RowData? get(String id) {
    final found = rows('select * from entries where id=?', [id]);
    if (found.isEmpty) return null;
    return found.first
      ..['tags'] = rows('select name from labels where eid=?', [
        id,
      ]).map((e) => e['name']).join(' ')
      ..['photos'] = rows(
        'select * from photos where eid=? order by position',
        [id],
      );
  }

  File image(String hash) {
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
      throw const FormatException();
    }
    return File(p.join(root.path, hash));
  }

  Uint8List bytes(String hash) {
    final b = image(hash).readAsBytesSync();
    return vault?.decode(b, hash) ?? b;
  }

  void putBytes(String hash, List<int> b) {
    final file = image(hash), tmp = File('${file.path}.part');
    tmp.writeAsBytesSync(vault?.encode(b, hash) ?? b, flush: true);
    tmp.renameSync(file.path);
  }

  RowData attach(String name, List<int> bytes) {
    if (bytes.isEmpty) throw const FormatException();
    final hash = sha256.convert(bytes).toString();
    final file = image(hash);
    if (!file.existsSync() ||
        sha256.convert(this.bytes(hash)).toString() != hash) {
      putBytes(hash, bytes);
    }
    final ext = p.extension(name).toLowerCase().replaceFirst('.', '');
    return {
      'id': uid(),
      'name': p.basename(name),
      'hash': hash,
      'bytes': bytes.length,
      'mime': ext == 'gpx'
          ? 'application/gpx+xml'
          : ext == 'pdf'
          ? 'application/pdf'
          : 'image/${ext == 'jpg' ? 'jpeg' : ext}',
    };
  }

  void collect() {
    final used = rows('select distinct hash from photos')
        .map((r) => r['hash'])
        .toSet();
    for (final d in rows('select json from drafts')) {
      for (final pic in jsonDecode(d['json'])['photos']) {
        used.add(pic['hash']);
      }
    }
    for (final f in root.listSync(followLinks: false).whereType<File>()) {
      final name = p.basename(f.path);
      if (RegExp(r'^[a-f0-9]{64}(\.part)?$').hasMatch(name) &&
          !used.contains(name)) {
        try {
          f.deleteSync();
        } on FileSystemException {
          /* retry on restart */
        }
      }
    }
  }

  RowData? draft(String slot) {
    final r = rows('select json from drafts where slot=?', [slot]);
    return r.isEmpty ? null : jsonDecode(r.first['json']);
  }

  void keep(String slot, RowData d) => execute(
    'insert or replace into drafts values(?,?)',
    [slot, jsonEncode(d)],
  );
  void discard(String slot) =>
      execute('delete from drafts where slot=?', [slot]);
  void insert(String table, RowData row) {
    final cols = db
        .select('pragma table_info($table)')
        .map((c) => c['name'] as String)
        .toList();
    if (cols.length != row.length || !cols.every(row.containsKey)) {
      throw const FormatException();
    }
    db.execute(
      'insert into $table values (${List.filled(cols.length, "?").join(",")})',
      cols.map((k) => row[k] as Object?).toList(),
    );
  }

  String save(RowData data, {bool batch = false}) {
    String work() {
      final d = {...data};
      final id = d['id'] ?? uid();
      final old = get(id);
      final ts = now().millisecondsSinceEpoch;
      final tags = normalize(d['tags'] ?? '');
      final photos = d['photos'] as List? ?? [];
      final project = (d['project'] ?? '').trim();
      final kind = d['kind'] ?? types.first;
      final expense = kind == '支出';
      final currency = expense ? d['currency'] ?? 'CNY' : null;
      final amount = expense ? minor(d['price'] ?? '', currency) : null;
      if (!types.contains(kind) || expense && amount == null) {
        throw const FormatException('请检查金额和币种');
      }
      if ((d['body'] ?? '').trim() == '' &&
          (d['title'] ?? '').trim() == '' &&
          photos.isEmpty &&
          !expense) {
        throw const FormatException('写点什么，或添加一张照片');
      }
      if (project != '') {
        db.execute('insert or ignore into projects(name) values(?)', [project]);
      }
      final local = DateTime.parse('${d['date']}T${d['time']}Z');
      final off = d['offset'] as int;
      final r = <String, dynamic>{
        'id': id,
        'kind': kind,
        'title': d['title'] ?? '',
        'body': d['body'] ?? '',
        'utc': local.subtract(Duration(minutes: off)).millisecondsSinceEpoch,
        'offset': off,
        'day': day(local),
        'endUtc': d['endUtc'],
        'created': old?['created'] ?? ts,
        'updated': ts,
        'deleted': null,
        'version': (old?['version'] ?? 0) + 1,
        'source': old?['source'] ?? d['source'] ?? 'manual',
        'meta': d['meta'] ?? old?['meta'] ?? '{}',
        'star': d['star'] ?? 0,
        'place': d['place'] ?? '',
        'city': d['city'] ?? '',
        'country': d['country'] ?? '',
        'lat': d['lat'],
        'lon': d['lon'],
        'crs': 'WGS84',
        'project': project == '' ? null : project,
        'amount': amount,
        'currency': currency,
        'category': expense ? d['category'] ?? '其他' : '',
      };
      r['search'] = searchText(r, tags);
      if (old != null) db.execute('delete from entries where id=?', [id]);
      insert('entries', r);
      for (final t in tags) {
        db.execute('insert into labels values(?,?,?)', [
          id,
          t.toLowerCase(),
          t,
        ]);
      }
      for (var i = 0; i < photos.length; i++) {
        insert('photos', {
          ...photos[i] as Map<String, dynamic>,
          'eid': id,
          'position': i,
        });
      }
      touch(id);
      discard(d['id'] ?? 'new');
      return id;
    }

    return batch ? work() : transaction(work);
  }

  static String searchText(RowData r, Iterable<String> tags) => [
    for (final key in [
      'title',
      'body',
      'place',
      'city',
      'country',
      'project',
      'category',
    ])
      r[key] ?? '',
    ...tags,
  ].join('\n').toLowerCase();
  void trash(String id, bool deleted) {
    final ts = now().millisecondsSinceEpoch;
    transaction(() {
      db.execute(
        'update entries set deleted=?,updated=?,version=version+1 where id=?',
        [deleted ? ts : null, ts, id],
      );
      touch(id);
      if (deleted) discard(id);
    });
  }

  void purge(String id) {
    transaction(() {
      db.execute('delete from entries where id=? and deleted is not null', [
        id,
      ]);
      if (get(id) == null) touch(id);
    });
    collect();
  }

  List<RowData> spending(String month) => rows(
    'select currency,sum(amount) total from entries where deleted is null and day like ? and amount is not null group by currency',
    ['$month%'],
  );
  List<RowData> places() => rows(
    "select place,city,country,count(*) n,max(day) recent from entries where deleted is null and place<>'' group by place,city,country order by recent desc",
  );
  String? option(String key) => rows('select value from options where name=?', [
    key,
  ]).firstOrNull?['value'];
  void setting(String key, String value) =>
      execute('insert or replace into options values(?,?)', [key, value]);
  void touch(String id) {
    final previous = rows('select * from heads where id=?', [id]).firstOrNull;
    final parents = previous == null
        ? []
        : [...jsonDecode(previous['parents']), previous['op']];
    db.execute('insert or replace into heads values(?,?,?)', [
      id,
      uid(),
      jsonEncode(parents),
    ]);
  }

  void close() {
    db.dispose();
    vault?.close();
  }
}
