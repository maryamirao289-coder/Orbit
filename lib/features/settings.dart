part of '../main.dart';

Future<void> seed(Store store) async {
  if (store.count(Filter()) + store.count(Filter()..trash = true) > 0) return;
  final data = await rootBundle.load('assets/tokyo.png');
  final image = store.attach(
    '东京暮色.png',
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
  );
  final now = store.now();
  final date = day(now),
      yesterday = day(DateTime(now.year, now.month, now.day - 1));
  store.transaction(() {
    void add(RowData e) => store.save({
      'date': date,
      'offset': 480,
      'time': '09:30',
      ...e,
    }, batch: true);
    add({
      'title': '达妙电机调试',
      'body': '检查 FDCAN 通信\n    记录总线状态，整理测试结果。',
      'tags': 'Robocon 调试',
      'project': 'R1',
      'place': '实验室',
      'city': '上海',
      'kind': '技术笔记',
      'star': 1,
    });
    add({
      'kind': '旅行',
      'date': yesterday,
      'time': '18:25',
      'offset': 540,
      'title': '东京的蓝调时刻',
      'place': '芝公园',
      'city': '东京',
      'country': '日本',
      'photos': [image],
      'body': '列车驶过天桥，街灯刚刚亮起来。',
    });
    add({
      'kind': '支出',
      'time': '00:15',
      'offset': 540,
      'title': '深夜拉面',
      'price': '1200',
      'currency': 'JPY',
      'category': '餐饮',
      'place': '新宿',
      'city': '东京',
      'country': '日本',
    });
    add({
      'kind': '支出',
      'time': '08:45',
      'price': '16.50',
      'currency': 'CNY',
      'category': '早餐',
      'place': '校园食堂',
      'city': '上海',
    });
    add({
      'kind': '日记',
      'date': day(DateTime(now.year - 1, now.month, now.day)),
      'body': '第一次参加校队招新。',
    });
  });
}

extension _Settings on _HomeState {
  Future<void> task(Future<void> Function() fn) async {
    if (busy) return;
    busy = true;
    refresh();
    try {
      await fn();
    } catch (_) {
      if (mounted) message(context, '操作未完成，请检查文件、版本、附件完整性、权限与磁盘空间');
    } finally {
      if (mounted) {
        busy = false;
        refresh();
      }
    }
  }

  void switched() {
    stopSamples();
    search.clear();
    filters[1] = Filter();
    filters[2] = Filter();
    filters[5] = Filter()..trash = true;
    go(0);
  }

  void toggleDemo() => task(() async {
    lib.toggleDemo();
    try {
      if (lib.demo) await seed(s);
    } catch (_) {
      lib.toggleDemo();
      rethrow;
    }
    switched();
  });
  void backup({bool locked = false}) => task(() async {
    if (!locked &&
        !await confirm(
          context,
          'ZIP 含全部正式记录、回收站和原始照片，未加密。请保存在可信位置。草稿不导出。',
          '导出明文备份',
        )) {
      return;
    }
    if (!mounted) return;
    var data = exportLibrary(s);
    if (locked) {
      final pass = await password(context, verify: true);
      if (pass == null) return;
      data = await protect(data, pass);
      if (mounted) await saveBytes(context, 'Orbit-$today.orbit', data);
      return;
    }
    final path = await FilePicker.platform.saveFile(
      dialogTitle: '保存备份',
      fileName: 'Orbit-$today-${s.now().millisecondsSinceEpoch}.zip',
      bytes: Platform.isAndroid ? data : null,
      type: FileType.custom,
      allowedExtensions: ['zip'],
    );
    if (path == null) return;
    if (!Platform.isAndroid) {
      final out = File(path);
      if (await out.exists()) {
        if (mounted) message(context, '为避免覆盖，请选择新文件名');
        return;
      }
      await out.writeAsBytes(data, flush: true);
    }
    if (mounted) message(context, '已导出明文 ZIP');
  });
  void restore() => task(() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['zip', 'orbit'],
    );
    if (res == null || !mounted) return;
    final file = File(res.files.single.path!);
    if (file.lengthSync() > maxBackup) {
      message(context, '备份超过 128 MiB');
      return;
    }
    if (!await confirm(context, '验证成功后将恢复到新建的明文个人库，需重新配对。原库仍可切回。', '恢复备份')) {
      return;
    }
    var data = await file.readAsBytes();
    if (encrypted(data)) {
      if (!mounted) return;
      final pass = await password(context);
      if (pass == null) return;
      data = await unlock(data, pass);
    }
    lib.restore(data);
    switched();
    if (mounted) message(context, '已验证并切换资料库');
  });
  void vaultAction({bool copy = false}) => task(() async {
    stopSamples();
    if (s.vault != null) {
      lib.lock();
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    } else {
      final existing = lib.hasVault;
      if (!existing &&
          !await confirm(
            context,
            '独立加密库只用口令解锁。没有找回服务，请另存加密备份。原个人库仍保留明文。解锁期间内容会驻留内存，切换或退出后锁定。',
            copy ? '复制个人库到加密库' : '创建空加密库',
          )) {
        return;
      }
      if (!mounted) return;
      final pass = await password(context, verify: !existing);
      if (pass == null) return;
      try {
        await lib.enter(pass, copy: copy);
      } catch (_) {
        if (mounted) message(context, '无法解锁，请检查口令、磁盘空间或其他打开的实例');
        return;
      }
    }
    switched();
  });
  List<Widget> settings() {
    final size =
        s
                .rows(
                  'select coalesce(sum(bytes),0) n from (select distinct hash,bytes from photos)',
                )
                .first['n']
            as int;
    return [
      heading(brand),
      panel(
        Text(
          '${lib.demo
              ? "演示空间"
              : s.vault != null
              ? "加密库 · 已解锁"
              : "个人空间 · ${lib.active}"}\n${s.count(Filter())} 条记录   ·   附件 ${(size / 1048576).toStringAsFixed(2)} MiB',
          style: const TextStyle(height: 1.8),
        ),
      ),
      ListTile(
        leading: const Icon(Icons.delete_outline),
        title: const Text('回收站'),
        trailing: Text('${s.count(Filter()..trash = true)} 条'),
        onTap: busy ? null : () => go(5),
      ),
      if (!lib.demo) ...[
        ListTile(
          leading: const Icon(Icons.enhanced_encryption_outlined),
          title: Text(
            s.vault != null
                ? '锁定并返回个人库'
                : lib.hasVault
                ? '解锁加密库'
                : '新建独立加密库',
          ),
          onTap: busy ? null : () => vaultAction(),
        ),
        if (!lib.hasVault)
          ListTile(
            title: const Text('复制个人库到新加密库'),
            subtitle: const Text('包含回收站，保留原明文库。'),
            onTap: busy ? null : () => vaultAction(copy: true),
          ),
        ...worldPanel(),
        ExpansionTile(
          leading: const Icon(Icons.folder_open_outlined),
          title: const Text('项目管理'),
          subtitle: const Text('归档后保留记录和搜索结果'),
          children: [
            if (s.rows('select name from projects limit 1').isEmpty)
              const ListTile(title: Text('在编辑器填写项目名即可创建')),
            for (final p in s.rows(
              'select * from projects order by archived,name',
            ))
              ListTile(
                title: Text(p['name']),
                onTap: () => go(
                  1,
                  title: p['name'],
                  filter: Filter()..project = p['name'],
                ),
                trailing: TextButton(
                  onPressed: () {
                    s.execute(
                      'update projects set archived=1-archived where name=?',
                      [p['name']],
                    );
                    refresh();
                  },
                  child: Text(p['archived'] == 1 ? '取消归档' : '归档'),
                ),
              ),
          ],
        ),
        ...archivePanel(),
        ListTile(
          leading: const Icon(Icons.sync),
          title: const Text('双端同步与冲突'),
          onTap: busy
              ? null
              : () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => ConnectView(s)),
                  );
                  if (mounted) refresh();
                },
        ),
        heading('手动迁移'),
        ListTile(
          leading: const Icon(Icons.lock_outline),
          title: const Text('导出口令加密备份'),
          onTap: busy ? null : () => backup(locked: true),
        ),
        const Text('明文 ZIP 上限 128 MiB，包含回收站，不含草稿。请在卸载前备份。', style: subtle),
        ListTile(
          leading: const Icon(Icons.file_upload_outlined),
          title: const Text('导出明文 ZIP'),
          onTap: busy ? null : backup,
        ),
        if (s.vault == null) ...[
          ListTile(
            leading: const Icon(Icons.file_download_outlined),
            title: const Text('恢复 ZIP 或加密备份'),
            onTap: busy ? null : restore,
          ),
          for (final id in lib.others)
            ListTile(
              title: const Text('切回保留的资料库'),
              subtitle: Text(id),
              onTap: busy
                  ? null
                  : () => task(() async {
                      if (await confirm(context, '当前资料库也会保留。', '切换资料库')) {
                        lib.revert(id);
                        switched();
                      }
                    }),
            ),
          ListTile(
            leading: const Icon(Icons.explore_outlined),
            title: const Text('进入独立演示空间'),
            onTap: busy ? null : toggleDemo,
          ),
        ],
      ],
      heading('存储位置'),
      SelectableText(s.root.path, style: subtle),
    ];
  }
}
