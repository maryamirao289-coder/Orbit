// Optional two-party TLS relay. No database, discovery or offline inbox.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

class Endpoint {
  final SecureSocket socket;
  final StreamIterator<String> lines;
  Endpoint(this.socket)
    : lines = StreamIterator(
        socket
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter()),
      );
  Future<String> read() async {
    if (!await lines.moveNext().timeout(const Duration(minutes: 2)) ||
        lines.current.length > 16777216) {
      throw const FormatException();
    }
    return lines.current;
  }

  Future<void> pipe(Endpoint to) async {
    while (true) {
      to.socket.writeln(await read());
      await to.socket.flush();
    }
  }
}

Endpoint? waiting;
Future<void> accept(SecureSocket raw, String token) async {
  final incoming = Endpoint(raw);
  try {
    if (await incoming.read() != token) throw const FormatException();
    final partner = waiting;
    if (partner == null) {
      waiting = incoming;
      Timer(const Duration(minutes: 2), () {
        if (waiting == incoming) {
          waiting = null;
          raw.destroy();
        }
      });
      return;
    }
    waiting = null;
    try {
      partner.socket.writeln('host');
      incoming.socket.writeln('join');
      await Future.any([partner.pipe(incoming), incoming.pipe(partner)]);
    } finally {
      partner.socket.destroy();
    }
  } catch (_) {
    /* No packet or credential logging. */
  } finally {
    if (waiting != incoming) raw.destroy();
  }
}

Future<void> main(List<String> args) async {
  final token = Platform.environment['ORBIT_RELAY_TOKEN'] ?? '';
  if (args.length != 2 || token.length < 32 || token.contains('\n')) {
    stderr.writeln('请指定证书链、私钥文件并设置至少 32 位的随机 ORBIT_RELAY_TOKEN');
    exitCode = 64;
    return;
  }
  final context = SecurityContext()
    ..useCertificateChain(args.first)
    ..usePrivateKey(args.last);
  final server = await SecureServerSocket.bind(
    InternetAddress.anyIPv4,
    47392,
    context,
  );
  server.listen((socket) => accept(socket, token), onError: (Object _) {});
}
