import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

Uint8List randomBytes(int n) {
  final rng = Random.secure();
  return Uint8List.fromList(List.generate(n, (_) => rng.nextInt(256)));
}

final cipher = AesGcm.with256bits();
Future<Uint8List> seal(
  SecretKey key,
  List<int> bytes, {
  List<int> aad = const [],
}) async =>
    (await cipher.encrypt(bytes, secretKey: key, aad: aad)).concatenation();
Future<Uint8List> unseal(
  SecretKey key,
  List<int> bytes, {
  List<int> aad = const [],
}) async => Uint8List.fromList(
  await cipher.decrypt(
    SecretBox.fromConcatenation(bytes, nonceLength: 12, macLength: 16),
    secretKey: key,
    aad: aad,
  ),
);
Future<Uint8List> derive(String password, List<int> salt) =>
    Isolate.run(() async {
      final k = await Pbkdf2(
        macAlgorithm: Hmac.sha256(),
        iterations: 600000,
        bits: 256,
      ).deriveKeyFromPassword(password: password, nonce: salt);
      return Uint8List.fromList(await k.extractBytes());
    });
final magic = ascii.encode('ORBIT01!');
bool encrypted(List<int> b) =>
    b.length > 52 &&
    List.generate(magic.length, (i) => b[i] == magic[i]).every((x) => x);
Future<Uint8List> protect(Uint8List plain, String password) async {
  final salt = randomBytes(16);
  final key = SecretKey(await derive(password, salt));
  return Uint8List.fromList([
    ...magic,
    ...salt,
    ...await seal(key, plain, aad: magic),
  ]);
}

Future<Uint8List> unlock(Uint8List data, String password) async {
  if (!encrypted(data)) throw const FormatException();
  final key = SecretKey(await derive(password, data.sublist(8, 24)));
  return unseal(key, Uint8List.sublistView(data, 24), aad: magic);
}
