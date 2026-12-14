part of '../main.dart';

const device = MethodChannel('orbit/device');
typedef Interval = (int, int);
int unionSeconds(List<Interval> spans) {
  spans.sort((a, b) => a.$1.compareTo(b.$1));
  var total = 0, last = 0;
  for (final (a, b) in spans) {
    if (b <= last || b <= a) continue;
    total += b - (a > last ? a : last);
    last = b;
  }
  return total;
}

String duration(int seconds) =>
    '${seconds ~/ 3600} 时 ${seconds ~/ 60 % 60} 分 ${seconds % 60} 秒';
List<Interval> intervals(RowData row) {
  final data = jsonDecode(row['meta']);
  return [
    for (final span in data['spans'] ?? []) (span[0] as int, span[1] as int),
  ];
}

String usageSummary(List<RowData> rows) {
  final all = <Interval>[];
  final totals = <String, int>{};
  for (final r in rows) {
    final parts = intervals(r);
    all.addAll(parts);
    final key = r['source'].split(':')[1];
    totals[key] = (totals[key] ?? 0) + unionSeconds(parts);
  }
  return [
    for (final item in totals.entries) '${item.key}  ${duration(item.value)}',
    '个人去重  ${duration(unionSeconds(all))}',
  ].join('\n');
}

extension _Archive on _HomeState {
  List<String> get excluded =>
      normalize(s.option('excluded') ?? '')
          .map((v) => v.toLowerCase())
          .toList();
  bool blocked(String name) =>
      name == '' ||
      excluded.contains(name.toLowerCase()) ||
      [
        'lockapp.exe',
        'logonui.exe',
        'screensaver.exe',
      ].contains(name.toLowerCase());
  void stopSamples() {
    sampling?.cancel();
    sampling = null;
    sampleAt = null;
    activeName = null;
    if (mounted) refresh();
  }

  void writeUsage(
    String platform,
    String date,
    List<List<dynamic>> spans, {
    bool append = false,
  }) {
    final id = s.option('collector') ?? uid();
    s.setting('collector', id);
    final source = 'activity:$platform:$id';
    final old = s.rows('select * from entries where day=? and source=?', [
      date,
      source,
    ]).firstOrNull;
    if (old != null &&
        (old['deleted'] != null ||
            jsonDecode(old['meta'])['corrected'] == true)) {
      return;
    }
    final merged = <dynamic>[
      if (append && old != null) ...jsonDecode(old['meta'])['spans'],
      ...spans,
    ];
    if (merged.isEmpty) return;
    final groups = <String, List<Interval>>{};
    for (final p in merged) {
      (groups[p[2]] ??= []).add((p[0], p[1]));
    }
    final body = groups.entries
        .map((v) => '${v.key}  ${duration(unionSeconds(v.value))}')
        .join('\n');
    final now = s.now();
    s.save({
      'id': old?['id'],
      'source': source,
      'date': date,
      'time': hm(now),
      'offset': now.timeZoneOffset.inMinutes,
      'title': '$platform 使用摘要',
      'body': body,
      'tags': '数字档案',
      'meta': jsonEncode({'spans': merged}),
    });
  }

  Future<void> sample() async {
    final current = sampling;
    if (current == null || busy || lib.demo) {
      sampleAt = null;
      return;
    }
    try {
      final name = await device.invokeMethod<String>('foreground') ?? '';
      if (current != sampling || !mounted) return;
      final now = s.now(), previous = sampleAt;
      sampleAt = now;
      if (previous != null &&
          name == activeName &&
          !blocked(name) &&
          day(now) == day(previous) &&
          now.difference(previous).inSeconds <= 20 &&
          now.isAfter(previous)) {
        writeUsage('Windows', day(now), [
          [
            previous.millisecondsSinceEpoch ~/ 1000,
            now.millisecondsSinceEpoch ~/ 1000,
            name,
          ],
        ], append: true);
        refresh();
      }
      activeName = name;
    } catch (_) {
      if (mounted) {
        stopSamples();
        message(context, '采样不可用，已暂停');
      }
    }
  }

  Future<void> startSamples() async {
    if (!await confirm(
          context,
          '仅在 Orbit 运行时，每 15 秒记录一次前台应用文件名和时间，不采集窗口标题。连续两次相同才计时。锁屏、空闲两分钟和休眠间隔跳过。按天保留至删除，可随时暂停。',
          '开始采集',
        ) ||
        !mounted) {
      return;
    }
    sampling = Timer.periodic(const Duration(seconds: 15), (_) => sample());
    sample();
    refresh();
  }

  Future<void> androidUsage() => task(() async {
    final now = s.now(), begin = DateTime(now.year, now.month, now.day);
    final events = await device.invokeListMethod<dynamic>('usage', {
      'start': begin.millisecondsSinceEpoch,
    });
    final spans = <List<dynamic>>[];
    String? app;
    int start = 0;
    for (final event in events ?? []) {
      final at = event[0] ~/ 1000 as int;
      final code = event[2];
      if (code == 1 ||
          code == 16 ||
          code == 18 ||
          code == 26 ||
          event[1] == app) {
        if (app != null && at > start && !blocked(app)) {
          spans.add([start, at, app]);
        }
        app = code == 1 ? event[1] : null;
        start = at;
      }
    }
    if (spans.isEmpty) {
      if (mounted) message(context, '无可用的完整使用时段，请检查授权');
      return;
    }
    writeUsage('Android', day(now), spans);
    if (mounted) message(context, '已按今天的完整前台时段归档');
  });
  Future<void> gitLog() => task(() async {
    final path = await FilePicker.platform.getDirectoryPath(
      dialogTitle: '选择本地 Git 仓库',
    );
    if (path == null || !mounted) return;
    if (!await confirm(
      context,
      '读取所选仓库当前分支最近 30 天的提交时间和短哈希，不读取文件、作者、提交消息或远端地址。仅本次执行。',
      '导入提交摘要',
    )) {
      return;
    }
    final result = await Process.run('git', [
      '--no-pager',
      '-C',
      path,
      'log',
      '--no-show-signature',
      '--since=30 days ago',
      '--format=%ct %h',
    ]);
    if (result.exitCode != 0) throw const FormatException();
    final repo = path.split(Platform.pathSeparator).last;
    final source = 'git:${digest(utf8.encode(path))}';
    final groups = <String, List<String>>{};
    for (final line in const LineSplitter().convert(result.stdout)) {
      final parts = line.split(' ');
      final d = DateTime.fromMillisecondsSinceEpoch(
        int.parse(parts.first) * 1000,
      );
      (groups[day(d)] ??= []).add('${hm(d)}  ${parts.last}');
    }
    s.transaction(() {
      for (final g in groups.entries) {
        final old = s.rows('select * from entries where source=? and day=?', [
          source,
          g.key,
        ]).firstOrNull;
        if (old != null &&
            (old['deleted'] != null ||
                jsonDecode(old['meta'])['corrected'] == true)) {
          continue;
        }
        s.save({
          'id': old?['id'],
          'source': source,
          'date': g.key,
          'time': g.value.first.substring(0, 5),
          'offset': DateTime.parse(g.key).timeZoneOffset.inMinutes,
          'title': '$repo · ${g.value.length} 次提交',
          'body': g.value.join('\n'),
          'project': repo,
          'kind': '技术笔记',
          'tags': '数字档案 Git',
        }, batch: true);
      }
    });
    if (mounted) message(context, '检查完成，共 ${groups.length} 个提交日');
  });
  Future<void> shared() async {
    if (!mounted || writing || busy || lib.demo) return;
    try {
      final map = await device.invokeMapMethod<String, dynamic>('shared');
      if (map == null || !mounted) return;
      if (s.draft('new') != null) {
        if (!await confirm(context, '已有草稿。将分享内容追加到草稿，保存前可以修改。', '追加到草稿')) {
          return;
        }
      }
      if (!mounted) return;
      final now = s.now();
      final draft =
          s.draft('new') ??
          {
            'date': day(now),
            'time': hm(now),
            'kind': '随记',
            'offset': now.timeZoneOffset.inMinutes,
            'star': 0,
            'currency': 'CNY',
            'photos': [],
          };
      final bytes = map['bytes'];
      if (bytes != null) {
        final ext = map['mime'].split('/').last;
        draft['photos'].add(s.attach('分享.$ext', bytes));
      }
      draft['body'] = [
        draft['body'] ?? '',
        map['text'],
      ].where((v) => v != '').join('\n');
      s.keep('new', draft);
      await edit();
    } catch (_) {
      if (mounted) message(context, '分享内容无法读取，请检查大小与授权');
    }
  }

  List<Widget> archivePanel() {
    final rows = s.rows(
      "select * from entries where day=? and source like 'activity:%' and deleted is null",
      [today],
    );
    return [
      ExpansionTile(
        leading: const Icon(Icons.timelapse),
        title: const Text('数字档案'),
        subtitle: Text(sampling != null ? '正在采集' : '实时采集已关闭'),
        children: [
          const Text(
            '按日生成可编辑的摘要，保存到手动删除为止。只汇总可确认的时段，缺少的时间未知。多端重叠按 UTC 区间合并。手动编辑将停止自动覆盖该条。',
            style: subtle,
          ),
          if (rows.isNotEmpty)
            ListTile(
              title: Text(usageSummary(rows)),
              subtitle: const Text('今天 · 查看原记录'),
              onTap: () => go(
                1,
                title: '今日数字档案',
                filter: Filter()
                  ..date = today
                  ..tag = '数字档案',
              ),
            ),
          if (Platform.isWindows) ...[
            ListTile(
              title: Text(sampling == null ? '开始前台应用采样' : '暂停采样'),
              onTap: busy
                  ? null
                  : sampling == null
                  ? startSamples
                  : stopSamples,
            ),
            ListTile(
              title: const Text('从指定 Git 仓库导入'),
              onTap: busy ? null : gitLog,
            ),
          ],
          if (Platform.isAndroid) ...[
            ListTile(
              title: const Text('管理系统使用情况访问权限'),
              onTap: () => device.invokeMethod('usageSettings'),
            ),
            ListTile(
              title: const Text('导入今天的应用使用时段'),
              onTap: busy ? null : androidUsage,
            ),
            ListTile(title: const Text('接收系统分享'), onTap: shared),
          ],
          ListTile(
            title: const Text('排除应用'),
            subtitle: Text(s.option('excluded') ?? '按进程名或包名排除'),
            onTap: () async {
              final names = await ask(
                context,
                '空格分隔，填完整进程名或包名',
                initial: s.option('excluded') ?? '',
              );
              if (names != null && mounted) {
                s.setting('excluded', names);
                refresh();
              }
            },
          ),
          TextButton(
            onPressed: () async {
              if (await confirm(context, '暂停采集并把应用和 Git 摘要移到回收站。', '移除自动摘要') &&
                  mounted) {
                stopSamples();
                for (final r in s.rows(
                  "select id from entries where (source like 'activity:%' or source like 'git:%') and deleted is null",
                )) {
                  s.trash(r['id'], true);
                }
                refresh();
              }
            },
            child: const Text('删除自动采集记录'),
          ),
        ],
      ),
    ];
  }
}
