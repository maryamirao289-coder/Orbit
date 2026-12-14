import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:uuid/uuid.dart';

import 'backup.dart';
import 'secure.dart';
import 'store.dart';

const _chunk = 65536;
String _uuid(String op, String field) =>
    const Uuid().v5(Namespace.url.value, 'orbit:$op:$field');
List<RowData> pending(Store s, String peer) => s.rows(
  'select * from heads h where not exists(select 1 from ack a where a.id=h.id and a.op=h.op and a.peer=?)',
  [peer],
);
RowData packet(Store s, RowData head) => {...head, 'record': s.get(head['id'])};
void merge(Store s, RowData msg) {
  final id = msg['id'] as String, op = msg['op'] as String;
  final parents = (jsonDecode(msg['parents']) as List).cast<String>();
  final local = s.rows('select * from heads where id=?', [id]).firstOrNull;
  if (local != null &&
      (local['op'] == op ||
          (jsonDecode(local['parents']) as List).contains(op))) {
    return;
  }
  final remote = msg['record'] as RowData?;
  final conflict = local != null && !parents.contains(local['op']);
  final original = s.get(id);

  void install(RowData? data, String key, {String? fork}) {
    s.db.execute('delete from entries where id=?', [key]);
    if (data == null) return;
    final row = {...data};
    final photos = row.remove('photos') as List;
    final tags = normalize(row.remove('tags'));
    if (fork != null) {
      row['id'] = key;
      row['title'] = '[冲突副本] ${row['title']}';
      row['source'] = 'conflict:$id';
      row['deleted'] = null;
    }
    require(
      types.contains(row['kind']) &&
          day(wall(row)) == row['day'] &&
          (row['currency'] == null || currencies.containsKey(row['currency'])),
    );
    row['search'] = Store.searchText(row, tags);
    if (row['project'] != null) {
      s.db.execute('insert or ignore into projects(name) values(?)', [
        row['project'],
      ]);
    }
    s.insert('entries', row);
    for (final t in tags) {
      s.db.execute('insert into labels values(?,?,?)', [
        key,
        t.toLowerCase(),
        t,
      ]);
    }
    for (final pic in photos) {
      require(s.bytes(pic['hash']).length == pic['bytes']);
      s.insert('photos', {
        ...pic as RowData,
        'eid': key,
        if (fork != null) 'id': _uuid(fork, pic['id']),
      });
    }
  }

  s.transaction(() {
    if (conflict) {
      final other = local['op'] as String;
      final remoteWins =
          remote == null ||
          original != null &&
              (remote['deleted'] != null && original['deleted'] == null ||
                  ((remote['deleted'] == null) ==
                          (original['deleted'] == null) &&
                      op.compareTo(other) > 0));
      final loser = remoteWins ? original : remote;
      final all = <String>{
        ...parents,
        ...jsonDecode(local['parents']),
        op,
        other,
      }.toList()..sort();
      final joint = _uuid(all.join(','), 'merge');
      final fork = _uuid(joint, 'copy');
      if (loser != null &&
          jsonEncode(original) != jsonEncode(remote) &&
          s.rows('select id from heads where id=?', [fork]).isEmpty) {
        install(loser, fork, fork: joint);
        s.db.execute('insert into heads values(?,?,?)', [
          fork,
          _uuid(joint, 'head'),
          '[]',
        ]);
      }
      if (remoteWins) install(remote, id);
      s.db.execute('insert or replace into heads values(?,?,?)', [
        id,
        joint,
        jsonEncode(all),
      ]);
    } else {
      install(remote, id);
      s.db.execute('insert or replace into heads values(?,?,?)', [
        id,
        op,
        jsonEncode(parents),
      ]);
    }
  });
}

class LinkSession {
  final Store store;
  final Future<bool> Function(String code, String peer) approve;
  final void Function(String) status;
  LinkSession(this.store, this.approve, this.status);
  ServerSocket? server;
  Socket? socket;
  late StreamIterator<String> lines;
  late SecretKey key;
  late String peer;
  bool cancelled = false;
  int sent = 0, received = 0;
  late bool host;
  void cancel() {
    cancelled = true;
    server?.close();
    socket?.destroy();
  }

  Future<void> start(
    String address, {
    int port = 47391,
    String? relayToken,
    void Function(int)? ready,
  }) async {
    host = address.isEmpty;
    try {
      if (relayToken != null) {
        socket = await SecureSocket.connect(
          address,
          47392,
          timeout: const Duration(seconds: 12),
        );
      } else if (host) {
        server = await ServerSocket.bind(InternetAddress.anyIPv4, port);
        ready?.call(server!.port);
        status('等待连接 · ${server!.port}（两分钟有效）');
        socket = await server!.first.timeout(const Duration(minutes: 2));
        await server!.close();
      } else {
        socket = await Socket.connect(
          address,
          port,
          timeout: const Duration(seconds: 10),
        );
      }
      if (cancelled) throw const FormatException();
      final sock = socket!;
      lines = StreamIterator(
        sock
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter()),
      );
      if (relayToken != null) {
        sock.writeln(relayToken);
        await sock.flush();
        status('已连接中继，等待对方…');
        final role = await _line();
        require(role == 'host' || role == 'join');
        host = role == 'host';
      }
      final x = X25519();
      final seed = store.option('deviceKey') ?? base64Encode(randomBytes(32));
      store.setting('deviceKey', seed);
      final pair = await x.newKeyPairFromSeed(base64Decode(seed));
      final pub = await pair.extractPublicKey();
      final hello = base64Encode([...pub.bytes, ...randomBytes(32)]);
      sock.writeln(digest(ascii.encode(hello)));
      await sock.flush();
      final commit = await _line();
      sock.writeln(hello);
      await sock.flush();
      final other = await _line();
      require(digest(ascii.encode(other)) == commit);
      final bytes = base64Decode(other);
      require(bytes.length == 64);
      final remote = SimplePublicKey(
        bytes.sublist(0, 32),
        type: KeyPairType.x25519,
      );
      peer = digest(remote.bytes);
      final secret = await x.sharedSecretKey(
        keyPair: pair,
        remotePublicKey: remote,
      );
      require((await secret.extractBytes()).any((v) => v != 0));
      final transcript = ascii.encode(host ? hello + other : other + hello);
      key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
        secretKey: secret,
        nonce: transcript,
        info: ascii.encode('orbit-lan-v1'),
      );
      final proof = await Hmac.sha256().calculateMac(
        transcript,
        secretKey: key,
      );
      final code =
          (ByteData.sublistView(Uint8List.fromList(proof.bytes)).getUint32(0) %
                  1000000)
              .toString()
              .padLeft(6, '0');
      final known = store.rows('select peer from peers where peer=?', [
        peer,
      ]).isNotEmpty;
      await _send({'known': known});
      final recognized = (await _read())['known'] == true;
      if (!known || !recognized) {
        require(await approve(code, peer).timeout(const Duration(seconds: 90)));
      }
      await _send({'ok': true});
      require((await _read())['ok'] == true && !cancelled);
      store.execute('insert or ignore into peers(peer) values(?)', [peer]);
      if (host) {
        await _push();
        await _pull();
      } else {
        await _pull();
        await _push();
      }
      store.execute('update peers set last=? where peer=?', [
        DateTime.now().millisecondsSinceEpoch,
        peer,
      ]);
      status('同步完成');
    } finally {
      await server?.close();
      socket?.destroy();
    }
  }

  Future<String> _line() async {
    require(
      !cancelled &&
          await lines.moveNext().timeout(const Duration(seconds: 110)),
    );
    require(lines.current.length < 16 * 1024 * 1024);
    return lines.current;
  }

  Future<void> _send(RowData msg) async {
    final data = await seal(
      key,
      utf8.encode(jsonEncode(msg)),
      aad: ascii.encode('$host:${sent++}'),
    );
    socket!.writeln(base64Encode(data));
    await socket!.flush();
  }

  Future<RowData> _read() async => jsonDecode(
    utf8.decode(
      await unseal(
        key,
        base64Decode(await _line()),
        aad: ascii.encode('${!host}:${received++}'),
      ),
    ),
  );
  Future<void> _push() async {
    final queue = pending(store, peer);
    var i = 0;
    for (final h in queue) {
      status('发送 ${++i} / ${queue.length}');
      final msg = packet(store, h);
      await _send(msg);
      for (final pic in msg['record']?['photos'] ?? []) {
        final offset = (await _read())['offset'] as int;
        final file = store.image(pic['hash']);
        require(offset >= 0 && offset <= pic['bytes']);
        if (offset == pic['bytes']) continue;
        if (store.vault != null) {
          final bytes = store.bytes(pic['hash']);
          for (int n = offset; n < bytes.length; n += _chunk) {
            await _send({
              'data': base64Encode(
                bytes.sublist(n, min(n + _chunk, bytes.length)),
              ),
            });
          }
          continue;
        }
        final input = await file.open();
        try {
          await input.setPosition(offset);
          for (int n = offset; n < pic['bytes']; n += _chunk) {
            final piece = await input.read(
              min(_chunk, (pic['bytes'] as int) - n),
            );
            require(piece.isNotEmpty);
            await _send({'data': base64Encode(piece)});
          }
        } finally {
          await input.close();
        }
      }
      require((await _read())['ack'] == h['op']);
      store.execute('insert or replace into ack values(?,?,?)', [
        peer,
        h['id'],
        h['op'],
      ]);
    }
    await _send({'end': true});
    require((await _read())['end'] == true);
  }

  Future<void> _pull() async {
    var i = 0;
    while (true) {
      final msg = await _read();
      if (msg['end'] == true) {
        await _send({'end': true});
        return;
      }
      status('接收第 ${++i} 条');
      for (final pic in msg['record']?['photos'] ?? []) {
        final file = store.image(pic['hash']);
        final length = pic['bytes'] as int;
        require(length > 0 && length <= maxBackup);
        if (file.existsSync() &&
            digest(store.bytes(pic['hash'])) == pic['hash']) {
          await _send({'offset': length});
          continue;
        }
        if (store.vault != null) {
          await _send({'offset': 0});
          final buf = BytesBuilder();
          while (buf.length < length) {
            final item = base64Decode((await _read())['data']);
            require(item.isNotEmpty && item.length <= _chunk);
            buf.add(item);
          }
          final data = buf.takeBytes();
          require(data.length == length && digest(data) == pic['hash']);
          store.putBytes(pic['hash'], data);
          continue;
        }
        final part = File('${file.path}.receiving');
        int offset = part.existsSync() ? part.lengthSync() : 0;
        if (offset >= length) {
          part.deleteSync();
          offset = 0;
        }
        await _send({'offset': offset});
        while (offset < length) {
          final b = base64Decode((await _read())['data']);
          require(
            b.isNotEmpty && b.length <= _chunk && offset + b.length <= length,
          );
          await part.writeAsBytes(b, mode: FileMode.append, flush: true);
          offset += b.length;
        }
        if (digest(part.readAsBytesSync()) != pic['hash']) {
          part.deleteSync();
          throw const FormatException();
        }
        part.renameSync(file.path);
      }
      merge(store, msg);
      store.execute('insert or replace into ack values(?,?,?)', [
        peer,
        msg['id'],
        msg['op'],
      ]);
      await _send({'ack': msg['op']});
    }
  }
}
