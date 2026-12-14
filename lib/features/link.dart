part of '../main.dart';

Future<String?> ask(
  BuildContext c,
  String label, {
  String initial = '',
  bool secret = false,
  int lines = 1,
}) async {
  var value = initial;
  return showDialog<String>(
    context: c,
    builder: (ctx) => AlertDialog(
      title: Text(label),
      content: TextFormField(
        initialValue: initial,
        autofocus: true,
        obscureText: secret,
        enableSuggestions: !secret,
        autocorrect: false,
        maxLines: lines,
        onChanged: (v) => value = v,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, value.trim()),
          child: const Text('确定'),
        ),
      ],
    ),
  );
}

Future<String?> password(BuildContext c, {bool verify = false}) async {
  final value = await ask(
    c,
    verify ? '设置至少 10 位口令，遗失无法恢复' : '输入口令',
    secret: true,
  );
  if (!c.mounted || value == null) return null;
  if (!verify) return value;
  if (value.length < 10) {
    message(c, '口令太短');
    return null;
  }
  if (await ask(c, '再次输入口令', secret: true) != value) {
    if (c.mounted) message(c, '两次输入不一致');
    return null;
  }
  return value;
}

Future<void> saveBytes(BuildContext c, String name, Uint8List data) async {
  final path = await FilePicker.platform.saveFile(
    fileName: name,
    bytes: Platform.isAndroid ? data : null,
  );
  if (path == null) return;
  if (!Platform.isAndroid) {
    final file = File(path);
    await file.create(exclusive: true);
    await file.writeAsBytes(data, flush: true);
  }
  if (c.mounted) message(c, '已保存到所选位置');
}

class ConnectView extends StatefulWidget {
  final Store s;
  const ConnectView(this.s, {super.key});
  @override
  State<ConnectView> createState() => _ConnectViewState();
}

class _ConnectViewState extends State<ConnectView> with WidgetsBindingObserver {
  LinkSession? session;
  String state = '仅双方前台打开此页时连接。首次连接请当面核对两端数字，相同才确认。已信任的设备会交换所有记录、删除状态和原始附件。';
  String addresses = '';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NetworkInterface.list(type: InternetAddressType.IPv4).then((nets) {
      if (mounted) {
        setState(
          () => addresses = nets
              .expand((n) => n.addresses)
              .map((a) => a.address)
              .join('  ·  '),
        );
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden) {
      session?.cancel();
    }
  }

  @override
  void dispose() {
    session?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> run(bool host, {bool relay = false}) async {
    final address = host
        ? ''
        : await ask(
            context,
            relay ? '自托管 TLS 中继域名 · 47392' : '对方的局域网 IPv4 地址',
            initial: relay ? '' : widget.s.option('host') ?? '',
          );
    if (!mounted ||
        address == null ||
        !relay &&
            !host &&
            InternetAddress.tryParse(address)?.type !=
                InternetAddressType.IPv4) {
      return;
    }
    if (!host && !relay) widget.s.setting('host', address);
    String? relayToken;
    if (relay) {
      if (!await confirm(
            context,
            '双方都需连接自己的中继 $address。中继可见地址、密文大小与时间。确认服务和证书可信，再输入临时令牌。',
            '连接自托管中继',
          ) ||
          !mounted) {
        return;
      }
      relayToken = await ask(context, '中继令牌（不保存）', secret: true);
      if (relayToken == null || relayToken.length < 32 || !mounted) return;
    }
    void update(String v) {
      if (mounted) setState(() => state = v);
    }

    final link = LinkSession(
      widget.s,
      (code, peer) async =>
          mounted &&
          await confirm(
            context,
            '核对码  $code\n设备指纹  ${peer.substring(0, 16)}\n两端数字相同且为自己的设备才可确认，有效期 90 秒。',
            '确认配对',
          ),
      update,
    );
    session = link;
    update('连接中…');
    try {
      await link.start(address, relayToken: relayToken);
    } catch (_) {
      update(link.cancelled ? '已取消' : '连接中断或验证失败。请检查网络和附件，重试时会续传。');
    } finally {
      if (mounted) setState(() => session = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    return Scaffold(
      appBar: AppBar(title: const Text('双端同步')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          heading('本机 IPv4 · TCP 47391'),
          SelectableText(addresses),
          const SizedBox(height: 16),
          Text(state),
          const SizedBox(height: 20),
          if (session != null) ...[
            const LinearProgressIndicator(),
            TextButton(onPressed: session!.cancel, child: const Text('取消同步')),
          ] else ...[
            FilledButton(
              onPressed: () => run(true),
              child: const Text('在本机等待连接'),
            ),
            OutlinedButton(
              onPressed: () => run(false),
              child: const Text('连接另一台设备'),
            ),
            TextButton(
              onPressed: () => run(false, relay: true),
              child: const Text('经自托管 TLS 中继连接'),
            ),
            heading('受信设备'),
            for (final p in s.rows('select * from peers'))
              ListTile(
                title: Text(p['peer'].toString().substring(0, 16)),
                subtitle: Text(
                  '上次成功  ${p['last'] == null ? '暂无' : DateTime.fromMillisecondsSinceEpoch(p['last']).toString().substring(0, 16)}\n待发送 ${pending(s, p['peer']).length} 项',
                ),
                trailing: TextButton(
                  onPressed: () async {
                    if (await confirm(context, '下次连接需要重新核对配对码。', '撤销信任')) {
                      s.execute('delete from peers where peer=?', [p['peer']]);
                      s.execute('delete from ack where peer=?', [p['peer']]);
                      if (mounted) setState(() {});
                    }
                  },
                  child: const Text('撤销'),
                ),
              ),
            heading('并发修改'),
            for (final r in s.rows(
              "select * from entries where source like 'conflict:%' and deleted is null",
            ))
              ExpansionTile(
                title: Text(summary(r)),
                children: [
                  for (final item in [s.get(r['source'].substring(9)), r])
                    ListTile(
                      title: Text(item == r ? '冲突副本' : '当前版本'),
                      subtitle: SelectableText(
                        item == null
                            ? '已清除'
                            : '${item['deleted'] == null ? '' : '已移入回收站 · '}${item['title']}\n${item['body']}',
                      ),
                    ),
                  TextButton(
                    onPressed: () async {
                      final id = r['source'].substring(9);
                      final original = s.get(id);
                      if (original == null || original['deleted'] != null) {
                        message(context, '请先在回收站恢复原文，或直接保留副本');
                        return;
                      }
                      final text = await ask(
                        context,
                        '合并正文，副本仍保留',
                        initial: "${original['body']}\n${r['body']}",
                        lines: 6,
                      );
                      if (text != null && mounted) {
                        s.save({
                          ...original,
                          'date': original['day'],
                          'time': hm(wall(original)),
                          'body': text,
                          if (original['amount'] != null)
                            'price': money(
                              original['amount'],
                              original['currency'],
                            ),
                        });
                        setState(() {});
                      }
                    },
                    child: const Text('合并到原文'),
                  ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}
