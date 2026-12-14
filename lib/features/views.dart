part of '../main.dart';

String dateLabel(String date) {
  final d = DateTime.parse(date);
  return '周${"一二三四五六日"[d.weekday - 1]}    ${d.year} 年 ${d.month} 月 ${d.day} 日';
}

String summary(RowData e) {
  final title = e['title'].trim();
  if (title != '') return title;
  final body = e['body'].trim();
  if (body != '') return body.split('\n').first;
  return e['kind'] == '支出'
      ? e['category'] == ''
            ? '支出'
            : e['category']
      : '照片';
}

Widget heading(String title, {Widget? action}) => Padding(
  padding: const EdgeInsets.only(top: 22, bottom: 12),
  child: Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      ?action,
    ],
  ),
);
Widget panel(Widget child) => Material(
  color: surface,
  borderRadius: BorderRadius.circular(18),
  child: Padding(padding: const EdgeInsets.all(16), child: child),
);
const subtle = TextStyle(color: muted, fontSize: 13);

extension _Views on _HomeState {
  Widget row(RowData e) {
    final (icon, tint) = kinds[e['kind']] ?? kinds.values.first;
    final info = [
      e['kind'],
      if (e['place'] != '') e['place'],
      if (e['tags'] != null) e['tags'],
      if (e['amount'] != null)
        "${money(e['amount'], e['currency'])} ${e['currency']}",
    ].join('  ·  ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Material(
        color: selected == e['id'] ? const Color(0xff223247) : surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: () => open(e['id']),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
            child: Row(
              children: [
                Column(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: tint.withValues(alpha: .105),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(icon, color: tint, size: 20),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      hm(wall(e)),
                      style: const TextStyle(
                        fontSize: 12,
                        color: muted,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        summary(e),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        info,
                        style: subtle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (e['star'] == 1)
                  const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Icon(
                      Icons.star_rounded,
                      color: Color(0xffffce80),
                      size: 19,
                    ),
                  ),
                if (e['cover'] != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: photo(s, e['cover'], size: 60),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget detail(String id, VoidCallback close) {
    final e = s.get(id)!;
    final trash = e['deleted'] != null;
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(e['kind'], style: const TextStyle(color: accent)),
              ),
              CloseButton(onPressed: close),
            ],
          ),
          Text(
            '${e['day']}   ${hm(wall(e))}   UTC${zone(e['offset'])}',
            style: subtle,
          ),
          if (e['endUtc'] != null)
            Text(
              '结束 · ${DateTime.fromMillisecondsSinceEpoch(e['endUtc'], isUtc: true).add(Duration(minutes: e['offset'])).toString().substring(0, 16)}',
              style: subtle,
            ),
          const SizedBox(height: 18),
          if (e['title'] != '')
            SelectableText(
              e['title'],
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
            ),
          if (jsonDecode(e['meta'])['sealed'] != null)
            FilledButton.tonal(
              onPressed: () => unsealNote(jsonDecode(e['meta'])),
              child: const Text('用口令打开胶囊'),
            ),
          if (e['amount'] != null)
            Text(
              '${money(e['amount'], e['currency'])} ${e['currency']}   ${e['category']}',
              style: const TextStyle(fontSize: 20, color: accent),
            ),
          if (e['body'] != '' && e['kind'] == '技术笔记')
            ExpansionTile(
              title: const Text('Markdown 预览'),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: SelectableText.rich(styled(e['body'])),
                ),
              ],
            ),
          if (!trash) ...backlinks(e, close),
          if (e['body'] != '')
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: SelectableText(
                e['body'],
                style: TextStyle(
                  fontSize: 16,
                  height: 1.6,
                  fontFamily: e['kind'] == '技术笔记' ? 'Consolas' : null,
                ),
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final pic in e['photos'])
                if (!pic['mime'].startsWith('image/'))
                  ActionChip(
                    label: Text(pic['name']),
                    onPressed: () async {
                      try {
                        await saveBytes(
                          context,
                          'Orbit.${pic['mime'] == 'application/pdf' ? 'pdf' : 'gpx'}',
                          s.bytes(pic['hash']),
                        );
                      } catch (_) {
                        if (mounted) message(context, '无法保存附件');
                      }
                    },
                  )
                else
                  InkWell(
                    onTap: () => preview(context, s, pic['hash']),
                    child: photo(s, pic['hash'], size: 126),
                  ),
            ],
          ),
          const SizedBox(height: 14),
          for (final key in [
            'place',
            'city',
            'country',
            'lat',
            'lon',
            'tags',
            'project',
          ])
            if (e[key] != null && e[key] != '')
              SelectableText('${labels[key]}   ${e[key]}', style: subtle),
          if (e['star'] == 1)
            const Text('★ 已收藏', style: TextStyle(color: accent)),
          const Divider(height: 32),
          Wrap(
            spacing: 8,
            children: [
              if (!trash)
                FilledButton(
                  onPressed: () {
                    close();
                    edit(id);
                  },
                  child: const Text('编辑'),
                ),
              TextButton(
                onPressed: () {
                  try {
                    s.trash(id, !trash);
                    close();
                    refresh();
                    message(context, trash ? '已恢复' : '已移入回收站');
                  } catch (_) {
                    message(context, '操作失败，请检查可用空间');
                  }
                },
                child: Text(trash ? '恢复' : '移入回收站'),
              ),
              if (trash)
                TextButton(
                  onPressed: () async {
                    if (await confirm(
                          context,
                          '将永久清除记录和没有其他引用的照片副本，无法撤销。',
                          '确认彻底删除',
                        ) &&
                        mounted) {
                      s.purge(id);
                      close();
                      refresh();
                    }
                  },
                  child: const Text('彻底删除'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  void filterChanged() {
    selected = null;
    reload(reset: true);
  }

  Widget choice(
    String name,
    String value,
    List<String> options,
    void Function(String) set,
  ) => PopupMenuButton<String>(
    tooltip: name,
    onSelected: (v) {
      set(v);
      filterChanged();
    },
    itemBuilder: (_) => [
      for (final item in {'', ...options})
        PopupMenuItem(value: item, child: Text(item == '' ? '全部$name' : item)),
    ],
    child: Chip(
      label: Text(value == '' ? name : value, overflow: TextOverflow.ellipsis),
      avatar: const Icon(Icons.expand_more, size: 18),
    ),
  );
  List<Widget> controls() => [
    if (tab == 2) ...knowledgeTools(),
    if (tab == 2)
      TextField(
        controller: search,
        focusNode: focus,
        onChanged: (v) {
          f.query = v;
          filterChanged();
        },
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search),
          hintText: '搜索正文、地点、项目或标签',
          suffixIcon: IconButton(
            tooltip: '清空',
            icon: const Icon(Icons.clear),
            onPressed: () {
              search.clear();
              f.query = '';
              filterChanged();
            },
          ),
        ),
      ),
    if (drill == null && tab != 5)
      Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ActionChip(
            avatar: const Icon(Icons.calendar_month_outlined, size: 17),
            label: Text(f.date == '' ? '跳转日期' : f.date),
            onPressed: () async {
              final d = await calendar(
                context,
                DateTime.parse(f.date == '' ? today : f.date),
              );
              if (d != null && mounted) {
                f.date = day(d);
                filterChanged();
              }
            },
          ),
          if (tab == 2) ...[
            choice('类型', f.kind, types, (v) => f.kind = v),
            choice(
              '标签',
              f.tag,
              s
                  .rows(
                    'select name from labels join entries on entries.id=eid where deleted is null group by norm order by norm',
                  )
                  .map((v) => v['name'] as String)
                  .toList(),
              (v) => f.tag = v,
            ),
            choice(
              '项目',
              f.project,
              s
                  .rows(
                    'select distinct project from entries where deleted is null and project is not null order by project',
                  )
                  .map((v) => v['project'] as String)
                  .toList(),
              (v) => f.project = v,
            ),
            FilterChip(
              label: const Text('收藏'),
              selected: f.starred,
              onSelected: (v) {
                f.starred = v;
                filterChanged();
              },
            ),
          ],
          TextButton(
            onPressed: () {
              filters[tab] = Filter();
              if (tab == 2) search.clear();
              filterChanged();
            },
            child: const Text('重置'),
          ),
        ],
      ),
    Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Text(
        entries.isEmpty
            ? tab == 5
                  ? '回收站为空'
                  : '没有符合条件的记录'
            : '共 ${s.count(f)} 条记录',
        style: subtle,
      ),
    ),
  ];
  Widget placeRow(RowData p) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.place_outlined, color: accent),
    title: Text(p['place']),
    subtitle: Text(
      [
        p['city'],
        p['country'],
        '最近 ${p['recent']}',
        '${p['n']} 条',
      ].where((v) => v != '').join(' · '),
    ),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => go(
      1,
      title: p['place'],
      filter: Filter()
        ..place = p['place']
        ..city = p['city']
        ..country = p['country'],
    ),
  );
  List<Widget> overview(bool split) {
    final d = DateTime.parse('${today}T00:00Z'), month = today.substring(0, 7);
    final now = Filter()..date = today;
    final days = [
      for (int i = 6; i >= 0; i--) day(d.subtract(Duration(days: i))),
    ];
    final counts = [for (final date in days) s.count(Filter()..date = date)];
    final peak = counts.reduce((a, b) => a > b ? a : b);
    final all = s.count(Filter());
    final recent = s.list(Filter(), limit: 3);
    final expenses = s.spending(month);
    final locations = s.places().take(3);
    final history = Filter()
      ..anniversary = today.substring(5)
      ..before = today;
    final anniversary = s.count(history);
    final draft = s.draft('new') != null;
    final cover = s
        .rows(
          "select e.id,e.place,e.day,p.hash from entries e join photos p on p.eid=e.id where e.deleted is null and p.mime like 'image/%' order by e.utc desc,e.id desc,p.position limit 1",
        )
        .firstOrNull;
    final birthday = s.option('birthday');
    final due = s.rows(
      r"select * from entries where deleted is null and json_extract(meta,'$.due')<=? and json_extract(meta,'$.due') is not null order by day desc limit 3",
      [today],
    );
    final banner = sky(
      d,
      cover,
      all == 0,
      birthday,
      draft,
      counts.last,
      () => go(1, title: '今天', filter: now),
    );
    if (all == 0) return [banner, heading('快速记录'), starters(draft)];
    final primary = <Widget>[
      for (final note in due)
        ListTile(
          leading: const Icon(Icons.mail_outline, color: accent),
          title: Text('时间胶囊已到期 · ${note['title']}'),
          onTap: () => open(note['id']),
        ),
      shortcuts(draft),
      heading(
        '最近记录',
        action: TextButton(onPressed: () => go(1), child: Text('全部 $all 条  ›')),
      ),
      for (int i = 0; i < recent.length; i++) ...[
        if (recent[i]['day'] != today &&
            (i == 0 || recent[i - 1]['day'] != recent[i]['day']))
          Padding(
            padding: const EdgeInsets.only(bottom: 8, top: 4),
            child: Text(dateLabel(recent[i]['day']), style: subtle),
          ),
        row(recent[i]),
      ],
    ];
    Widget card(
      String title,
      IconData icon,
      List<Widget> children, {
      String? value,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, color: accent, size: 19),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (value != null) Text(value, style: subtle),
              ],
            ),
            const SizedBox(height: 15),
            ...children,
          ],
        ),
      ),
    );
    final sections = <String, Widget>{
      '近七天': card(
        '近七天',
        Icons.bar_chart_rounded,
        value: '共 ${counts.reduce((a, b) => a + b)} 条',
        [
          TweenAnimationBuilder<double>(
            duration: motion(context, 680),
            tween: Tween(begin: 0, end: 1),
            builder: (_, t, _) => Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (int i = 0; i < 7; i++)
                  Expanded(
                    child: InkWell(
                      onTap: () => go(
                        1,
                        title: days[i],
                        filter: Filter()..date = days[i],
                      ),
                      child: Column(
                        children: [
                          FittedBox(child: Text('${counts[i]}', style: subtle)),
                          const SizedBox(height: 6),
                          Container(
                            width: 22,
                            height: peak == 0
                                ? 4
                                : 4 +
                                      60 *
                                          counts[i] /
                                          peak *
                                          Curves.easeOutCubic.transform(
                                            (t * 1.5 - i * .08).clamp(0.0, 1.0),
                                          ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              color: counts[i] == 0
                                  ? const Color(0xff394453)
                                  : null,
                              gradient: counts[i] == 0
                                  ? null
                                  : LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: i == 6
                                          ? const [
                                              Color(0xffade9ff),
                                              Color(0xff659bf4),
                                            ]
                                          : const [
                                              Color(0xff7e9cc9),
                                              Color(0xff445b84),
                                            ],
                                    ),
                            ),
                          ),
                          const SizedBox(height: 7),
                          FittedBox(
                            child: Text(
                              i == 6
                                  ? '今天'
                                  : '周${"一二三四五六日"[DateTime.parse(days[i]).weekday - 1]}',
                              style: subtle,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      '本月支出': card('本月支出', Icons.account_balance_wallet_outlined, [
        if (expenses.isEmpty) const Text('本月暂无支出', style: subtle),
        for (final r in expenses)
          InkWell(
            onTap: () => go(
              1,
              title: '$month · ${r['currency']}',
              filter: Filter()
                ..month = month
                ..currency = r['currency'],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Text(r['currency'], style: subtle),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      money(r['total'], r['currency']),
                      style: const TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: muted),
                ],
              ),
            ),
          ),
      ]),
      '最近地点': card('最近地点', Icons.public_rounded, [
        if (locations.isEmpty) const Text('还没有地点', style: subtle),
        for (final place in locations) placeRow(place),
      ]),
      '历史上的今天': Column(
        children: [
          heading(
            '历史上的今天',
            action: TextButton(
              onPressed: () => go(1, title: '历史上的今天', filter: history),
              child: Text('$anniversary 条  ›'),
            ),
          ),
          for (final e in s.list(history, limit: 3)) row(e),
        ],
      ),
    };
    final stats = [for (final name in order(s)) sections[name]!];
    return [
      banner,
      const SizedBox(height: 22),
      if (!split) ...[
        ...primary,
        const SizedBox(height: 14),
        ...stats,
      ] else
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 63,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: primary,
              ),
            ),
            const SizedBox(width: 26),
            Expanded(
              flex: 37,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: stats,
              ),
            ),
          ],
        ),
    ];
  }

  List<Widget> footprints() {
    final places = s.places(),
        cities = s.rows(
          "select city,country,count(*) n from entries where deleted is null and city<>'' group by city,country order by n desc",
        );
    final pics = s.rows(
      "select eid,hash from photos join entries on entries.id=eid where deleted is null and mime like 'image/%' and place<>'' order by utc desc,position limit 60",
    );
    return [
      FilledButton.tonalIcon(
        onPressed: () async {
          final id = await Navigator.push<String>(
            context,
            MaterialPageRoute(builder: (_) => Atlas(s)),
          );
          if (mounted) {
            refresh();
            if (id != null) open(id);
          }
        },
        icon: const Icon(Icons.public),
        label: const Text('离线地图与 GPX'),
      ),
      heading('国家和地区'),
      Wrap(
        spacing: 8,
        children: [
          for (final r in s.rows(
            "select country,count(*) n from entries where deleted is null and country<>'' group by country",
          ))
            ActionChip(
              label: Text("${r['country']} · ${r['n']}"),
              onPressed: () => go(
                1,
                title: r['country'],
                filter: Filter()..country = r['country'],
              ),
            ),
        ],
      ),
      heading('城市 · ${cities.length}'),
      if (cities.isEmpty) const Text('记录城市后，这里会显示到访次数', style: subtle),
      Wrap(
        spacing: 8,
        children: [
          for (final c in cities)
            ActionChip(
              label: Text('${c['city']}  ${c['n']}'),
              onPressed: () => go(
                1,
                title: c['city'],
                filter: Filter()
                  ..city = c['city']
                  ..country = c['country'],
              ),
            ),
        ],
      ),
      heading('照片墙 · 最近 60 张'),
      if (pics.isEmpty) const Text('还没有带地点的照片', style: subtle),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final p in pics)
            InkWell(
              onTap: () => open(p['eid']),
              child: photo(s, p['hash'], size: 96),
            ),
        ],
      ),
      heading('地点 · ${places.length}'),
      if (places.isEmpty) const Text('填写地名就能留下足迹，无需开启定位。', style: subtle),
      for (final p in places) placeRow(p),
    ];
  }
}
