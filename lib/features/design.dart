part of '../main.dart';

Duration motion(BuildContext c, int ms) =>
    Duration(milliseconds: MediaQuery.disableAnimationsOf(c) ? 0 : ms);

Widget reveal(BuildContext c, Object id, Widget child, {bool side = false}) =>
    TweenAnimationBuilder<double>(
      key: ValueKey(id),
      duration: motion(c, 330),
      curve: Curves.easeOutCubic,
      tween: Tween(begin: 0, end: 1),
      child: child,
      builder: (_, t, w) => Transform.translate(
        offset: side ? Offset(22 * (1 - t), 0) : Offset(0, 12 * (1 - t)),
        child: Opacity(opacity: t, child: w),
      ),
    );

const kinds = {
  '随记': (Icons.edit_note_rounded, accent),
  '日记': (Icons.auto_stories_outlined, Color(0xffc5b2ff)),
  '技术笔记': (Icons.code_rounded, Color(0xff6ad5c4)),
  '旅行': (Icons.flight_takeoff_rounded, Color(0xffffb499)),
  '支出': (Icons.account_balance_wallet_outlined, Color(0xffffd38a)),
};

class _Dusk extends CustomPainter {
  final double t;
  const _Dusk(this.t);
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, r = math.min(w * .073, h * .122);
    final moon = Offset(w * .745, h * (.29 + .08 * (1 - t)));
    final rect = Offset.zero & size;
    final brush = Paint();
    canvas.drawRect(
      rect,
      brush
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xff0a1836),
            Color(0xff345695),
            Color(0xff9f99cd),
            Color(0xffffcaa6),
            Color(0xff426199),
            Color(0xff101931),
          ],
          stops: [0, .32, .5, .64, .65, 1],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      brush
        ..shader = const RadialGradient(
          colors: [Color(0x85ffefcb), Color(0x27ffcacf), Colors.transparent],
          stops: [0, .35, 1],
        ).createShader(Rect.fromCircle(center: moon, radius: r * 4)),
    );
    brush.shader = null;
    final rand = math.Random(712);
    for (int i = 0; i < w * .21; i++) {
      final pt = Offset(rand.nextDouble() * w, rand.nextDouble() * h * .51);
      canvas.drawCircle(
        pt,
        rand.nextDouble() * .95 + .2,
        brush
          ..color = Colors.white.withValues(
            alpha: rand.nextDouble() * .65 + .16,
          ),
      );
      if (i % 22 == 0) {
        canvas.drawLine(
          pt - const Offset(0, 4),
          pt + const Offset(0, 4),
          brush,
        );
        canvas.drawLine(
          pt - const Offset(3, 0),
          pt + const Offset(3, 0),
          brush,
        );
      }
    }
    canvas.save();
    canvas.translate(moon.dx, moon.dy);
    canvas.rotate(-.32);
    final path = Rect.fromCenter(
      center: Offset.zero,
      width: r * 6.6,
      height: r * 1.23,
    );
    canvas.drawOval(
      path,
      brush
        ..color = const Color(0x8afff2ce)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .9,
    );
    brush.style = PaintingStyle.fill;
    final angle = 3.4 + t * 2.45;
    canvas.drawCircle(
      Offset(
        math.cos(angle) * path.width / 2,
        math.sin(angle) * path.height / 2,
      ),
      r * .081,
      brush..color = const Color(0xffffd697),
    );
    canvas.drawCircle(
      Offset.zero,
      r,
      brush
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xfffffbe0), Color(0xffffdbad)],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: r)),
    );
    brush.shader = null;
    canvas.drawArc(
      path,
      0,
      math.pi,
      false,
      brush
        ..style = PaintingStyle.stroke
        ..color = const Color(0x90ffffff),
    );
    brush.style = PaintingStyle.fill;
    canvas.restore();
    void ridge(
      int layer,
      double base,
      double depth,
      Color color, {
      bool trees = false,
    }) {
      final p = Path()..moveTo(0, h);
      double jitter = 0;
      for (double x = 0; x <= w + 1; x++) {
        final u = x / w;
        jitter = .91 * jitter + rand.nextDouble() - .5;
        final y =
            h *
                (base -
                    depth *
                        (.8 * math.sin(u * 12 + layer * 2) +
                            .24 * math.cos(u * 33 + layer) +
                            .11 * math.sin(87 * u + layer) +
                            3 * (u - .74).abs())) +
            jitter * 1.3;
        p.lineTo(x, y);
        if (trees && rand.nextDouble() < .32) {
          final a = (.008 + rand.nextDouble() * .066) * h;
          p
            ..lineTo(x - a * .18, y)
            ..lineTo(x, y - a)
            ..lineTo(x + a * .18, y);
        }
      }
      p
        ..lineTo(w, h)
        ..close();
      canvas.drawPath(p, brush..color = color);
    }

    ridge(1, .65, .062, const Color(0xff737ba6));
    ridge(2, .68, .082, const Color(0xff475885));
    ridge(3, .72, .055, const Color(0xff2b4068), trees: true);
    final lake = Rect.fromLTWH(0, h * .724, w, h * .276);
    canvas.drawRect(
      lake,
      brush
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff8899c6), Color(0xff263d66), Color(0xff101a31)],
        ).createShader(lake),
    );
    brush.shader = null;
    for (int i = 0; i < w; i++) {
      final y = rand.nextDouble(), x = rand.nextDouble() * w;
      canvas.drawRect(
        Rect.fromLTWH(
          x,
          h * (.724 + .276 * y),
          rand.nextDouble() * w * .032,
          .8,
        ),
        brush
          ..color = (x - moon.dx).abs() < r * (.3 + y) * rand.nextDouble()
              ? const Color(0xbaffdbb1)
              : const Color(0x3060749e),
      );
    }
    ridge(5, 1.01, .12, const Color(0xff192d4b), trees: true);
    ridge(6, 1.12, .14, const Color(0xff0c182a), trees: true);
  }

  @override
  bool shouldRepaint(_Dusk old) => old.t != t;
}

extension _Design on _HomeState {
  Widget rail(bool large) {
    Widget destination(int i) {
      final chosen = tab == i;
      final ink = chosen ? accent : muted;
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: AnimatedContainer(
          duration: motion(context, 210),
          decoration: BoxDecoration(
            color: chosen ? const Color(0xff23354a) : Colors.transparent,
            borderRadius: BorderRadius.circular(13),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(13),
              onTap: busy ? null : () => go(i),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  vertical: 14,
                  horizontal: large ? 18 : 4,
                ),
                child: Wrap(
                  alignment: large ? WrapAlignment.start : WrapAlignment.center,
                  spacing: large ? 15 : 7,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(symbols[i], color: ink, size: 21),
                    Text(
                      sections[i],
                      style: TextStyle(
                        color: ink,
                        fontSize: 15,
                        fontWeight: chosen
                            ? FontWeight.w600
                            : FontWeight.normal,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      width: large ? 196 : 112,
      color: const Color(0xff151920),
      child: LayoutBuilder(
        builder: (_, box) => SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 14),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(0, box.maxHeight - 44),
            ),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      Image.asset(mark, width: 44, height: 44),
                      if (large)
                        const Text(
                          'Orbit',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                            letterSpacing: .6,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 30),
                  FilledButton(
                    onPressed: busy ? null : () => edit(),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(60, 48),
                    ),
                    child: Text(large ? '＋  新建记录' : '新建'),
                  ),
                  if (large)
                    const Padding(
                      padding: EdgeInsets.only(top: 9),
                      child: Center(
                        child: Text(
                          'Ctrl  +  N',
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                      ),
                    ),
                  const SizedBox(height: 26),
                  for (int i = 0; i < 4; i++) destination(i),
                  const Spacer(),
                  const Divider(height: 36, color: Color(0xff2b313a)),
                  destination(5),
                  destination(4),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget sky(
    DateTime d,
    RowData? cover,
    bool empty,
    String? birthday,
    bool draft,
    int count,
    VoidCallback todayTap,
  ) {
    return LayoutBuilder(
      builder: (c, box) {
        final small = box.maxWidth < 600;
        final pad = small ? 20.0 : 32.0;
        return ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Stack(
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: cover == null
                      ? TweenAnimationBuilder<double>(
                          duration: motion(c, 1400),
                          curve: Curves.easeOutCubic,
                          tween: Tween(begin: 0, end: 1),
                          builder: (_, t, _) => CustomPaint(painter: _Dusk(t)),
                        )
                      : Image(
                          image: managed(s, cover['hash'], 1600),
                          fit: BoxFit.cover,
                          alignment: const Alignment(0, -.44),
                          errorBuilder: (_, _, _) =>
                              const CustomPaint(painter: _Dusk(1)),
                        ),
                ),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: small && empty
                          ? Alignment.bottomCenter
                          : Alignment.centerLeft,
                      end: small && empty
                          ? Alignment.topCenter
                          : Alignment.centerRight,
                      colors: const [
                        Color(0xee0b1426),
                        Color(0x9b101932),
                        Colors.transparent,
                      ],
                      stops: small ? [0, .44, .84] : [0, .29, .67],
                    ),
                  ),
                ),
              ),
              Container(
                constraints: BoxConstraints(
                  minHeight: empty
                      ? (small
                            ? 420
                            : (MediaQuery.sizeOf(c).height * .53).clamp(
                                330.0,
                                530.0,
                              ))
                      : (small ? 215 : 280),
                ),
                padding: EdgeInsets.all(pad),
                alignment: Alignment.bottomLeft,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${d.year}    /    星期${"一二三四五六日"[d.weekday - 1]}',
                      style: const TextStyle(
                        fontSize: 14,
                        letterSpacing: 2,
                        color: Color(0xffe1eeff),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${d.month}月${d.day}日',
                      style: TextStyle(
                        fontSize: small ? 31 : 44,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1,
                        color: Colors.white,
                      ),
                    ),
                    if (birthday != null)
                      Text(
                        '人生第 ${d.difference(DateTime.parse('${birthday}T00:00Z')).inDays + 1} 天',
                        style: const TextStyle(color: Colors.white),
                      ),
                    const SizedBox(height: 16),
                    if (empty) ...[
                      const Text(
                        '留下一张照片，或写几句今天的事。',
                        style: TextStyle(
                          color: Color(0xffdae6f7),
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        children: [
                          FilledButton.icon(
                            onPressed: busy ? null : () => edit(),
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            label: Text(draft ? '继续上次的草稿' : '记下第一件事'),
                          ),
                          if (!lib.demo && s.vault == null)
                            TextButton(
                              onPressed: busy ? null : toggleDemo,
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                              ),
                              child: const Text('看看独立演示空间'),
                            ),
                        ],
                      ),
                    ] else
                      Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        children: [
                          _glass(
                            Icons.calendar_today_outlined,
                            '今天 $count 条',
                            todayTap,
                          ),
                          if (cover != null)
                            _glass(
                              Icons.photo_outlined,
                              cover['place'] == ''
                                  ? cover['day']
                                  : cover['place'],
                              () => open(cover['id']),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _glass(IconData icon, String label, VoidCallback tap) =>
      TextButton.icon(
        style: TextButton.styleFrom(
          backgroundColor: const Color(0x99081323),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 14),
        ),
        onPressed: tap,
        icon: Icon(icon, size: 16),
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      );

  Widget starters(bool draft) {
    if (draft) return shortcuts(true);
    const ideas = {
      '随记': '捕捉闪过的想法',
      '日记': '写下今天的故事',
      '技术笔记': '整理代码和心得',
      '旅行': '记录沿途风景',
      '支出': '记下刚才的花费',
    };
    return LayoutBuilder(
      builder: (c, box) {
        if (box.maxWidth < 790) return shortcuts(false);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final item in kinds.entries) ...[
              if (item.key != kinds.keys.first) const SizedBox(width: 14),
              Expanded(
                child: Material(
                  color: surface,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    hoverColor: item.value.$2.withValues(alpha: .09),
                    onTap: busy ? null : () => edit(null, item.key),
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: item.value.$2.withValues(
                                  alpha: .1,
                                ),
                                foregroundColor: item.value.$2,
                                child: Icon(item.value.$1),
                              ),
                              const Spacer(),
                              const Icon(
                                Icons.north_east_rounded,
                                color: muted,
                                size: 16,
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),
                          Text(
                            item.key,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(ideas[item.key]!, style: subtle),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget shortcuts(bool draft) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      if (draft)
        FilledButton.icon(
          onPressed: () => edit(),
          icon: const Icon(Icons.edit_outlined),
          label: const Text('继续上次的草稿'),
        )
      else
        for (final item in kinds.entries)
          TextButton.icon(
            style: TextButton.styleFrom(
              backgroundColor: surface,
              foregroundColor: const Color(0xffe3eaf6),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              minimumSize: const Size(0, 44),
            ),
            onPressed: busy ? null : () => edit(null, item.key),
            icon: Icon(item.value.$1, color: item.value.$2, size: 19),
            label: Text(item.key),
          ),
    ],
  );
}
