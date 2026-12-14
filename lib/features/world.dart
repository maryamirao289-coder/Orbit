part of '../main.dart';

const cards = ['近七天', '本月支出', '最近地点', '历史上的今天'];
List<String> order(Store s) =>
    (s.option('order') ?? cards.join(',')).split(',');

extension _World on _HomeState {
  Future<void> arrange() async {
    final list = order(s);
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (c, paint) => AlertDialog(
          title: const Text('概览顺序'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (int i = 0; i < list.length; i++)
                ListTile(
                  title: Text(list[i]),
                  trailing: IconButton(
                    tooltip: '上移',
                    onPressed: i == 0
                        ? null
                        : () => paint(() {
                            list.insert(i - 1, list.removeAt(i));
                          }),
                    icon: const Icon(Icons.arrow_upward),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                s.setting('order', list.join(','));
                Navigator.pop(c);
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (mounted) refresh();
  }

  Future<void> personal(String type) async {
    final now = s.now();
    if (type == '生日') {
      final d = await showDatePicker(
        context: context,
        initialDate: DateTime.tryParse(s.option('birthday') ?? '') ?? now,
        firstDate: DateTime(1000),
        lastDate: now,
      );
      if (d != null && mounted) {
        s.setting('birthday', day(d));
        refresh();
      }
      return;
    }
    final title = await ask(context, '$type · 名称或简短记录');
    if (!mounted || title == null || title == '') return;
    final meta = <String, dynamic>{};
    var text = '';
    if (type == '时间胶囊') {
      final target = await showDatePicker(
        context: context,
        initialDate: now,
        firstDate: DateUtils.dateOnly(now),
        lastDate: DateTime(9999),
      );
      if (!mounted || target == null) return;
      meta['due'] = day(target);
      final content = await ask(context, '到期时在应用内提醒（标题和日期可见）', lines: 5);
      if (!mounted || content == null || content.isEmpty) return;
      final encrypt = await confirm(
        context,
        '开启后只有口令才能解密。日期仅控制界面提醒，不是密码学定时解锁。取消则按普通明文保存。',
        '加密封存',
      );
      if (!mounted) return;
      if (encrypt) {
        final pass = await password(context, verify: true);
        if (pass == null) return;
        meta['sealed'] = base64Encode(
          await protect(utf8.encode(content), pass),
        );
        text = '已加密 · ${day(target)} 提醒';
      } else {
        text = content;
      }
    } else {
      final extra = await ask(context, '$type · 详情（选填）', lines: 4);
      if (extra == null) return;
      text = extra;
    }
    if (!mounted) return;
    final id = s.save({
      'date': day(now),
      'time': hm(now),
      'offset': now.timeZoneOffset.inMinutes,
      'title': title,
      'body': text,
      'tags': type,
      'meta': jsonEncode(meta),
    });
    refresh();
    open(id);
  }

  Future<void> unsealNote(RowData data) async {
    final pass = await password(context);
    if (!mounted || pass == null) return;
    try {
      final text = utf8.decode(
        await unlock(base64Decode(data['sealed']), pass),
      );
      if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('时间胶囊'),
            content: SingleChildScrollView(child: SelectableText(text)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('关闭'),
              ),
            ],
          ),
        );
      }
    } catch (_) {
      if (mounted) message(context, '口令不正确或数据损坏');
    }
  }

  List<Widget> worldPanel() => [
    ExpansionTile(
      leading: const Icon(Icons.auto_awesome_outlined),
      title: const Text('个人世界与回顾'),
      children: [
        ListTile(title: const Text('年度图文报告与照片回放'), onTap: annual),
        ListTile(title: const Text('概览卡片排序'), onTap: arrange),
        ListTile(
          title: const Text('生日 · 仅保存在本库'),
          subtitle: Text(s.option('birthday') ?? '未设置'),
          onTap: () => personal('生日'),
          trailing: ifBirthday(),
        ),
        const Text('按需记录，不自动推断。点名称查看原文，点加号创建。', style: subtle),
        for (final name in [
          '目标',
          '人生章节',
          '纪念物',
          '时间胶囊',
          '睡眠',
          '运动',
          '情绪',
          '精力',
        ])
          ListTile(
            title: Text(name),
            onTap: () => go(1, title: name, filter: Filter()..tag = name),
            trailing: IconButton(
              tooltip: '添加$name',
              onPressed: () => personal(name),
              icon: const Icon(Icons.add),
            ),
          ),
      ],
    ),
  ];
  Widget? ifBirthday() => s.option('birthday') == null
      ? null
      : IconButton(
          tooltip: '清除生日',
          onPressed: () {
            s.execute("delete from options where name='birthday'");
            refresh();
          },
          icon: const Icon(Icons.clear),
        );
  Future<void> annual() async {
    final id = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => YearBook(s)),
    );
    if (mounted && id != null) open(id);
  }
}

Uint8List cleanPicture(Uint8List bytes, int width) {
  final source = im.decodeImage(bytes)!;
  final rotated = im.bakeOrientation(source);
  final copy = im.copyResize(rotated, width: width);
  final clean = im.Image(width: copy.width, height: copy.height);
  im.compositeImage(clean, copy);
  return im.encodeJpg(clean, quality: 84);
}

Uint8List animation(List<Uint8List> photos) {
  final encoder = im.GifEncoder();
  for (final photo in photos) {
    final source = im.bakeOrientation(im.decodeImage(photo)!);
    final scale = source.width / source.height > 1.5
        ? 720 / source.width
        : 480 / source.height;
    final frame = im.Image(width: 720, height: 480);
    final pic = im.copyResize(source, width: (scale * source.width).round());
    im.compositeImage(
      frame,
      pic,
      dstX: (720 - pic.width) ~/ 2,
      dstY: (480 - pic.height) ~/ 2,
    );
    encoder.addFrame(frame, duration: 200);
  }
  return encoder.finish()!;
}

class YearBook extends StatefulWidget {
  final Store s;
  const YearBook(this.s, {super.key});
  @override
  State<YearBook> createState() => _YearBookState();
}

class _YearBookState extends State<YearBook> {
  late int year = widget.s.now().year;
  String intro = '', title = '';
  bool location = false, coords = false, working = false;
  final selected = <String>{};
  final edits = <String, String>{};
  late List<RowData> rows;
  Store get s => widget.s;
  void load() {
    selected.clear();
    edits.clear();
    intro = s.option('intro$year') ?? '';
    title = s.option('title$year') ?? '$year · 我的轨迹';
    rows = s.rows(
      "select e.*,(select hash from photos where eid=e.id and mime like 'image/%' order by position limit 1) cover from entries e where deleted is null and day like ? order by utc,id",
      ['$year-%'],
    );
    final saved = s.option('report$year');
    if (saved != null) {
      final obj = jsonDecode(saved);
      selected.addAll((obj['ids'] as List).cast<String>());
      edits.addAll(Map<String, String>.from(obj['edits']));
    } else {
      selected.addAll(
        rows
            .where((r) => r['star'] == 1)
            .take(20)
            .map((r) => r['id'] as String),
      );
    }
  }

  void save() {
    s.setting('intro$year', intro);
    s.setting('title$year', title);
    s.setting(
      'report$year',
      jsonEncode({'ids': selected.toList(), 'edits': edits}),
    );
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  String entryText(RowData r) =>
      edits[r['id']] ??
      [r['title'], r['body']].where((v) => v != '').join('\n');
  List<RowData> get chosen =>
      rows.where((e) => selected.contains(e['id'])).toList();
  Future<void> output({bool movie = false}) async {
    final items = chosen;
    final images = items.where((r) => r['cover'] != null).toList();
    if (movie && images.length < 2) {
      message(context, '请至少选择两条带照片的记录');
      return;
    }
    if (!await confirm(
          context,
          '即将本地导出 ${movie ? '${images.length} 张照片组成的 GIF' : '${items.length} 条记录的 HTML'}。每条取首图，重新编码去除原始元数据。请检查正文和画面是否含敏感信息。不会自动分享。',
          '确认导出',
        ) ||
        !mounted) {
      return;
    }
    setState(() => working = true);
    try {
      save();
      if (movie) {
        require(images.length <= 24);
        final bytes = [for (final r in images) s.bytes(r['cover'])];
        final data = await Isolate.run(() => animation(bytes));
        if (mounted) await saveBytes(context, 'Orbit-$year.gif', data);
      } else {
        final esc = const HtmlEscape().convert;
        final out = StringBuffer(
          '<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>${esc(title)}</title><style>body{font:17px/1.8 system-ui;background:#101216;color:#f1f4f9;max-width:760px;margin:auto;padding:5vw}article{border-top:1px solid #374154;padding:32px 0}img{width:100%;border-radius:18px}time{color:#8dc9ff}p{white-space:pre-wrap;overflow-wrap:anywhere}</style><main contenteditable="true"><h1>${esc(title)}</h1><p>${esc(intro)}</p>',
        );
        for (final r in items) {
          out.write(
            '<article><time>${esc(r['day'])} ${location ? esc(r['place']) : ''} ${coords && r['lat'] != null ? "${r['lat']}, ${r['lon']}" : ""}</time><p>${esc(entryText(r))}</p>',
          );
          if (r['cover'] != null) {
            final b = s.bytes(r['cover']);
            final image = await Isolate.run(() => cleanPicture(b, 1000));
            out.write(
              '<img alt="照片" src="data:image/jpeg;base64,${base64Encode(image)}">',
            );
          }
          out.write('</article>');
        }
        out.write('</main>');
        if (mounted) {
          await saveBytes(
            context,
            'Orbit-$year.html',
            utf8.encode(out.toString()),
          );
        }
      }
    } catch (_) {
      if (mounted) message(context, '导出未完成，请检查文件、空间和选择数量');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> playback() async {
    final pics = chosen.where((r) => r['cover'] != null).toList();
    if (pics.isEmpty) {
      message(context, '请勾选有照片的记录');
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => Playback(s, pics)),
    );
  }

  @override
  Widget build(BuildContext c) {
    final years = {
      s.now().year,
      for (final r in s.rows(
        'select distinct substr(day,1,4) y from entries where deleted is null order by y desc',
      ))
        int.parse(r['y']),
    };
    final bills = s.rows(
      'select currency,sum(amount) total from entries where day like ? and deleted is null and amount is not null group by currency',
      ['$year-%'],
    );
    final months = rows
        .map((r) => (r['day'] as String).substring(0, 7))
        .toSet();
    return Scaffold(
      appBar: AppBar(
        title: DropdownButton<int>(
          value: year,
          items: [
            for (final y in years)
              DropdownMenuItem(value: y, child: Text('$y 年')),
          ],
          onChanged: working
              ? null
              : (y) => setState(() {
                  save();
                  year = y!;
                  load();
                }),
        ),
        actions: [
          IconButton(
            tooltip: '保存报告草案',
            onPressed: () {
              save();
              message(c, '草案已保存在本库');
            },
            icon: const Icon(Icons.save_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: AbsorbPointer(
          absorbing: working,
          child: ListView.builder(
            padding: const EdgeInsets.all(18),
            itemCount: rows.length + 1,
            itemBuilder: (c, i) {
              if (i == 0) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ListTile(
                      title: Text(title, style: const TextStyle(fontSize: 23)),
                      subtitle: Text(intro == '' ? '编辑标题与序言' : intro),
                      trailing: const Icon(Icons.edit),
                      onTap: () async {
                        final name = await ask(c, '报告标题', initial: title);
                        if (name == null || !c.mounted) return;
                        final text = await ask(
                          c,
                          '序言',
                          initial: intro,
                          lines: 4,
                        );
                        if (text != null && mounted) {
                          setState(() {
                            title = name;
                            intro = text;
                            save();
                          });
                        }
                      },
                    ),
                    Text(
                      '${rows.length} 条记录 · ${months.length} 个有记录的月份',
                      style: subtle,
                    ),
                    Wrap(
                      spacing: 10,
                      children: [
                        for (final b in bills)
                          ActionChip(
                            label: Text(
                              "${money(b['total'], b['currency'])} ${b['currency']}",
                            ),
                            onPressed: () => showModalBottomSheet<void>(
                              context: c,
                              builder: (ctx) => ListView(
                                children: [
                                  for (final row in rows.where(
                                    (e) => e['currency'] == b['currency'],
                                  ))
                                    ListTile(
                                      title: Text(summary(row)),
                                      subtitle: Text(row['day']),
                                      onTap: () {
                                        Navigator.pop(ctx);
                                        Navigator.pop(c, row['id']);
                                      },
                                    ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                    SwitchListTile(
                      title: const Text('导出地点名称'),
                      value: location,
                      onChanged: (v) => setState(() => location = v),
                    ),
                    SwitchListTile(
                      title: const Text('导出经纬度'),
                      value: coords,
                      onChanged: (v) => setState(() => coords = v),
                    ),
                    if (working) const LinearProgressIndicator(),
                    Wrap(
                      spacing: 6,
                      children: [
                        FilledButton(
                          onPressed: chosen.isEmpty ? null : output,
                          child: Text('导出图文 · ${chosen.length}'),
                        ),
                        TextButton(
                          onPressed: playback,
                          child: const Text('照片回放'),
                        ),
                        TextButton(
                          onPressed: () => output(movie: true),
                          child: const Text('导出 GIF（2–24 张）'),
                        ),
                      ],
                    ),
                    const Text('勾选纳入报告，点正文改写报告副本，箭头查看原文。', style: subtle),
                  ],
                );
              }
              final r = rows[i - 1];
              return ListTile(
                leading: Checkbox(
                  value: selected.contains(r['id']),
                  onChanged: (v) => setState(() {
                    if (v == true) {
                      selected.add(r['id']);
                    } else {
                      selected.remove(r['id']);
                    }
                    save();
                  }),
                ),
                title: Text(r['day']),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (r['cover'] != null) photo(s, r['cover']),
                    Text(
                      entryText(r),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
                onTap: () async {
                  final v = await ask(
                    c,
                    '编辑报告副本',
                    initial: entryText(r),
                    lines: 6,
                  );
                  if (v != null && mounted) {
                    setState(() {
                      edits[r['id']] = v;
                      save();
                    });
                  }
                },
                trailing: IconButton(
                  tooltip: '查看原文',
                  onPressed: () => Navigator.pop(c, r['id']),
                  icon: const Icon(Icons.chevron_right),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class Playback extends StatefulWidget {
  final Store s;
  final List<RowData> pics;
  const Playback(this.s, this.pics, {super.key});
  @override
  State<Playback> createState() => _PlaybackState();
}

class _PlaybackState extends State<Playback> {
  Timer? timer;
  int index = 0;
  bool playing = true;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (playing) setState(() => index = (index + 1) % widget.pics.length);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final r = widget.pics[index];
    return Scaffold(
      appBar: AppBar(
        title: Text(r['day']),
        actions: [
          IconButton(
            onPressed: () => setState(() => playing = !playing),
            icon: Icon(playing ? Icons.pause : Icons.play_arrow),
          ),
        ],
      ),
      body: Center(child: photo(widget.s, r['cover'], full: true)),
    );
  }
}
