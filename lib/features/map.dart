part of '../main.dart';

List<List<Offset>> gpx(List<int> bytes) {
  final xml = XmlDocument.parse(utf8.decode(bytes));
  final segments = <List<Offset>>[];
  for (final segment in xml.findAllElements('trkseg')) {
    final points = <Offset>[];
    for (final node in segment.findElements('trkpt')) {
      final lat = double.parse(node.getAttribute('lat')!),
          lon = double.parse(node.getAttribute('lon')!);
      require(lat.abs() <= 90 && lon.abs() <= 180);
      points.add(Offset(lon, lat));
    }
    if (points.isNotEmpty) segments.add(points);
  }
  require(segments.isNotEmpty);
  return segments;
}

Offset project(Offset geo) => Offset((geo.dx + 180) * 4, (90 - geo.dy) * 4);

class Atlas extends StatefulWidget {
  final Store s;
  const Atlas(this.s, {super.key});
  @override
  State<Atlas> createState() => _AtlasState();
}

class _AtlasState extends State<Atlas> {
  final transform = TransformationController();
  final land = Path();
  List<List<Offset>> track = [];
  double progress = 1, scale = 1;
  bool ready = false, marking = false;
  Timer? replay;
  Store get s => widget.s;
  @override
  void initState() {
    super.initState();
    rootBundle.loadString('assets/land.json').then((v) {
      for (final feature in jsonDecode(v)['features']) {
        for (final ring in feature['geometry']['coordinates']) {
          land.addPolygon([
            for (final p in ring)
              project(Offset(p[0].toDouble(), p[1].toDouble())),
          ], true);
        }
      }
      if (mounted) setState(() => ready = true);
    });
  }

  @override
  void dispose() {
    transform.dispose();
    replay?.cancel();
    super.dispose();
  }

  void center(Offset point, double zoom) {
    final p = project(point), sz = context.size!;
    scale = zoom;
    transform.value = Matrix4.identity()
      ..translateByDouble(
        sz.width / 2 - p.dx * zoom,
        sz.height * .35 - p.dy * zoom,
        0,
        1,
      )
      ..scaleByDouble(zoom, zoom, 1, 1);
    setState(() {});
  }

  void play() {
    replay?.cancel();
    setState(() => progress = 0);
    replay = Timer.periodic(const Duration(milliseconds: 60), (t) {
      setState(() => progress = (t.tick / 180).clamp(0, 1));
      if (progress >= 1) t.cancel();
    });
  }

  void loadTrack(List<int> data) {
    final segments = gpx(data);
    setState(() {
      track = segments;
      progress = 1;
    });
    center(segments.first.first, 5);
    play();
  }

  Future<void> importGpx() async {
    try {
      final p = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['gpx'],
      );
      if (p == null || !mounted) return;
      final file = p.files.single;
      require(file.size < 12000000);
      final bytes = File(file.path!).readAsBytesSync();
      final segments = gpx(bytes);
      final now = s.now();
      final start = segments.first.first;
      s.save({
        'date': day(now),
        'time': hm(now),
        'offset': now.timeZoneOffset.inMinutes,
        'kind': '旅行',
        'source': 'gpx',
        'title': file.name,
        'place': 'GPX 起点',
        'body':
            '导入日期归档 · ${segments.length} 段实测轨迹，${segments.expand((e) => e).length} 个点',
        'lat': start.dy,
        'lon': start.dx,
        'photos': [s.attach(file.name, bytes)],
      });
      loadTrack(bytes);
    } catch (_) {
      if (mounted) message(context, '无法导入，请选择含 trkseg 和 trkpt 的 GPX（小于 12 MB）');
    }
  }

  Future<void> pin(Offset local) async {
    if (!marking) return;
    final lon = local.dx / 4 - 180, lat = 90 - local.dy / 4;
    if (lon.abs() > 180 || lat.abs() > 90) return;
    final label = await ask(
      context,
      '标记地点 · ${lat.toStringAsFixed(3)}, ${lon.toStringAsFixed(3)}',
    );
    if (!mounted || label == null || label.isEmpty) return;
    final now = s.now();
    s.save({
      'date': day(now),
      'time': hm(now),
      'offset': now.timeZoneOffset.inMinutes,
      'kind': '旅行',
      'title': label,
      'place': label,
      'lat': lat,
      'lon': lon,
    });
    setState(() => marking = false);
  }

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<RowData>>{};
    for (final row in s.rows(
      'select id,place,day,title,lon,lat from entries where deleted is null and lat is not null order by utc desc',
    )) {
      final pt = project(Offset(row['lon'], row['lat']));
      (groups['${(pt.dx * scale / 44).round()},${(pt.dy * scale / 44).round()}'] ??=
              [])
          .add(row);
    }
    final routes = s.rows(
      "select e.title,p.hash from entries e join photos p on p.eid=e.id where deleted is null and p.mime='application/gpx+xml' order by e.utc desc",
    );
    final size = MediaQuery.sizeOf(context);
    final z = (size.width / 1440).clamp(.15, 1.0);
    if (!ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (transform.value == Matrix4.identity() && scale == 1) {
      scale = z;
      transform.value = Matrix4.diagonal3Values(z, z, 1);
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('离线世界'),
        actions: [
          IconButton(
            tooltip: '回到全图',
            onPressed: () => center(Offset.zero, z),
            icon: const Icon(Icons.public),
          ),
          IconButton(
            tooltip: '导入 GPX',
            onPressed: importGpx,
            icon: const Icon(Icons.file_open_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: InteractiveViewer(
                transformationController: transform,
                constrained: false,
                minScale: z,
                maxScale: 4096,
                boundaryMargin: const EdgeInsets.all(2000),
                onInteractionEnd: (_) =>
                    setState(() => scale = transform.value.getMaxScaleOnAxis()),
                child: GestureDetector(
                  onTapUp: (e) => pin(e.localPosition),
                  child: SizedBox(
                    width: 1440,
                    height: 720,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _Earth(land, track, progress, scale),
                          ),
                        ),
                        for (final group in groups.values)
                          Positioned(
                            left:
                                project(
                                  Offset(
                                    group.first['lon'],
                                    group.first['lat'],
                                  ),
                                ).dx -
                                21,
                            top:
                                project(
                                  Offset(
                                    group.first['lon'],
                                    group.first['lat'],
                                  ),
                                ).dy -
                                21,
                            child: Transform.scale(
                              scale: 1 / scale,
                              child: InkWell(
                                onTap: () => showModalBottomSheet<void>(
                                  context: context,
                                  builder: (ctx) => ListView(
                                    shrinkWrap: true,
                                    children: [
                                      for (final r in group)
                                        ListTile(
                                          title: Text(r['place']),
                                          subtitle: Text(
                                            "${r['day']} · ${r['title']}",
                                          ),
                                          onTap: () {
                                            Navigator.pop(ctx);
                                            Navigator.pop(context, r['id']);
                                          },
                                        ),
                                    ],
                                  ),
                                ),
                                child: CircleAvatar(
                                  radius: 21,
                                  backgroundColor: accent,
                                  foregroundColor: bg,
                                  child: Text('${group.length}'),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (track.isNotEmpty)
              Row(
                children: [
                  IconButton(
                    tooltip: '重播',
                    onPressed: play,
                    icon: const Icon(Icons.replay),
                  ),
                  Expanded(
                    child: Slider(
                      value: progress,
                      onChanged: (v) {
                        replay?.cancel();
                        setState(() => progress = v);
                      },
                    ),
                  ),
                ],
              ),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: () => setState(() => marking = !marking),
                  icon: const Icon(Icons.add_location_alt_outlined),
                  label: Text(marking ? '点击地图标记 · 再按取消' : '手动标点'),
                ),
                if (routes.isNotEmpty)
                  PopupMenuButton<int>(
                    onSelected: (i) {
                      try {
                        loadTrack(s.bytes(routes[i]['hash']));
                      } catch (_) {
                        message(context, '轨迹文件缺失或损坏');
                      }
                    },
                    itemBuilder: (_) => [
                      for (var i = 0; i < routes.length; i++)
                        PopupMenuItem(
                          value: i,
                          child: Text(routes[i]['title']),
                        ),
                    ],
                    child: const Chip(label: Text('GPX 回放')),
                  ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.all(10),
              child: Text(
                'Natural Earth 1:110m · WGS84 等距圆柱投影\n离线示意图，仅绘制有坐标的地点。轨迹按采样点回放。',
                textAlign: TextAlign.center,
                style: subtle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Earth extends CustomPainter {
  final Path land;
  final List<List<Offset>> track;
  final double progress, zoom;
  _Earth(this.land, this.track, this.progress, this.zoom);
  @override
  void paint(Canvas c, Size size) {
    c.drawRect(Offset.zero & size, Paint()..color = const Color(0xff12202e));
    c.drawPath(land, Paint()..color = const Color(0xff385468));
    final brush = Paint()
      ..color = Colors.amber
      ..strokeWidth = 2 / zoom;
    int n = (track.expand((e) => e).length * progress).round();
    Offset? last;
    for (final segment in track) {
      Offset? previous;
      for (final p in segment) {
        if (n-- <= 0) break;
        last = project(p);
        if (previous != null && (last.dx - previous.dx).abs() < 720) {
          c.drawLine(previous, last, brush);
        }
        previous = last;
      }
    }
    if (last != null) c.drawCircle(last, 6 / zoom, brush);
  }

  @override
  bool shouldRepaint(_Earth old) =>
      old.progress != progress || old.track != track || old.zoom != zoom;
}
