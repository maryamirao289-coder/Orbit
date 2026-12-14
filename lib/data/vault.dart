import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:path/path.dart' as p;

import 'secure.dart';

// A separate password-protected library. SQLite runs only in memory.
// All durable tables and each attachment have independent authenticated nonces.
class Vault {
  final Directory root;
  final SecretKeyData _key;
  final Uint8List salt;
  final _cipher = DartAesGcm();
  final RandomAccessFile _lock;
  Vault._(this.root, this._key, this.salt, this._lock);
  File get index => File(p.join(root.path, 'library.enc'));
  static Future<Vault> open(Directory root, String password) async {
    root.createSync(recursive: true);
    final lock = File(p.join(root.path, 'vault.lock'))
        .openSync(mode: FileMode.append);
    try {
      lock.lockSync(FileLock.exclusive);
      final file = File(p.join(root.path, 'library.enc'));
      final salt = file.existsSync()
          ? file.readAsBytesSync().sublist(0, 16)
          : randomBytes(16);
      final key = SecretKeyData(await derive(password, salt));
      return Vault._(root, key, salt, lock);
    } catch (_) {
      lock.closeSync();
      rethrow;
    }
  }

  Uint8List encode(List<int> bytes, String label) => _cipher
      .encryptSync(
        bytes,
        secretKeyData: _key,
        nonce: randomBytes(12),
        aad: utf8.encode(label),
      )
      .concatenation();
  Uint8List decode(List<int> bytes, String label) => Uint8List.fromList(
    _cipher.decryptSync(
      SecretBox.fromConcatenation(bytes, nonceLength: 12, macLength: 16),
      secretKeyData: _key,
      aad: utf8.encode(label),
    ),
  );
  Map<String, dynamic>? read() {
    if (!index.existsSync()) return null;
    return jsonDecode(
      utf8.decode(decode(index.readAsBytesSync().sublist(16), 'Orbit.Vault.1')),
    );
  }

  void write(Map<String, dynamic> data) {
    final file = File('${index.path}.new');
    final body = encode(utf8.encode(jsonEncode(data)), 'Orbit.Vault.1');
    file.writeAsBytesSync(
      (BytesBuilder(copy: false)
            ..add(salt)
            ..add(body))
          .takeBytes(),
      flush: true,
    );
    file.renameSync(index.path);
  }

  void close() {
    _key.destroy();
    _lock.closeSync();
  }
}
