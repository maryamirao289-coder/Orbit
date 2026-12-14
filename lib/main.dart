import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:image/image.dart' as im;

import 'package:xml/xml.dart';
import 'package:markdown/markdown.dart' as md;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';

import 'data/store.dart';
import 'data/secure.dart';
import 'data/sync.dart';
import 'data/backup.dart';
import 'features/editor.dart';
part 'features/link.dart';
part 'features/world.dart';
part 'features/knowledge.dart';
part 'features/archive.dart';
part 'features/map.dart';
part 'features/views.dart';
part 'features/settings.dart';

const brand = 'Orbit · 轨迹', mark = 'assets/orbit.png';
const sections = ['概览', '时间轴', '记忆', '足迹', '设置', '回收站'];
const symbols = [
  Icons.space_dashboard_outlined,
  Icons.view_timeline_outlined,
  Icons.bookmarks_outlined,
  Icons.location_on_outlined,
  Icons.settings_outlined,
  Icons.delete_outline,
];
const bg = Color(0xff101216);
final libraries = Provider<Libraries>((_) => throw StateError('未打开资料库'));
final revision = StateProvider<int>((_) => 0);
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final lib = Libraries(await getApplicationSupportDirectory());
    runApp(
      ProviderScope(
        overrides: [libraries.overrideWithValue(lib)],
        child: const Orbit(),
      ),
    );
  } catch (_) {
    runApp(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: Text('无法打开资料库，请检查磁盘空间及访问权限。原数据已保留。')),
        ),
      ),
    );
  }
}

class Orbit extends StatefulWidget {
  const Orbit({super.key});
  @override
  State<Orbit> createState() => _OrbitState();
}

class _OrbitState extends State<Orbit> {
  late final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, state) => const Home(),
        routes: [
          GoRoute(
            path: 'write',
            builder: (_, state) => Consumer(
              builder: (c, ref, _) => Editor(
                ref.read(libraries).current,
                id: state.extra as String?,
              ),
            ),
          ),
        ],
      ),
    ],
  );
  @override
  void dispose() {
    router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    routerConfig: router,
    title: brand,
    debugShowCheckedModeBanner: false,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    builder: (c, w) => MediaQuery(
      data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true),
      child: w!,
    ),
    theme: ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bg,
      colorScheme: const ColorScheme.dark(
        primary: accent,
        surface: surface,
        onSurface: Color(0xfff1f4f9),
        onSurfaceVariant: muted,
        secondaryContainer: Color(0xff23374a),
        onSecondaryContainer: accent,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: bg,
        scrolledUnderElevation: 0,
      ),
      dividerColor: const Color(0xff2b313a),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
      chipTheme: const ChipThemeData(showCheckmark: false),
      fontFamilyFallback: const [
        'Microsoft YaHei UI',
        'Microsoft YaHei',
        'Noto Sans CJK SC',
      ],
    ),
  );
}

class Home extends ConsumerStatefulWidget {
  const Home({super.key});
  @override
  ConsumerState<Home> createState() => _HomeState();
}

class _HomeState extends ConsumerState<Home> with WidgetsBindingObserver {
  Libraries get lib => ref.read(libraries);
  Store get s => lib.current;
  int tab = 0, origin = 0;
  bool wide = false, busy = false, writing = false;
  String? selected;
  String today = '';
  late Timer clock;
  Timer? sampling;
  String? activeName;
  DateTime? sampleAt;
  final search = TextEditingController(), focus = FocusNode();
  final filters = {1: Filter(), 2: Filter(), 5: Filter()..trash = true};
  Filter? drill;
  String caption = '';
  Filter get f => drill ?? filters[tab]!;
  final scroll = ScrollController();
  int limit = 40;
  List<RowData> entries = [];
  @override
  void initState() {
    super.initState();
    today = day(s.now());
    WidgetsBinding.instance.addObserver(this);
    clock = Timer.periodic(const Duration(seconds: 20), (_) => tick());
    scroll.addListener(more);
    if (Platform.isAndroid) {
      device.setMethodCallHandler((call) async {
        if (call.method == 'incoming') await shared();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        shared();
      });
    }
  }

  void tick() {
    if (mounted && day(s.now()) != today) {
      today = day(s.now());
      refresh();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) tick();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    clock.cancel();
    sampling?.cancel();
    if (Platform.isAndroid) device.setMethodCallHandler(null);
    scroll.dispose();
    search.dispose();
    focus.dispose();
    super.dispose();
  }

  bool repositioning = false;
  void more() {
    if (repositioning) return;
    if (scroll.hasClients &&
        scroll.position.extentAfter < 400 &&
        filters.containsKey(tab) &&
        entries.length == limit) {
      final next = s.list(f, offset: limit);
      setState(() {
        entries.addAll(next);
        limit += 40;
      });
    }
  }

  void reload({bool reset = false}) {
    if (reset) {
      limit = 40;
      repositioning = true;
      if (scroll.hasClients) scroll.jumpTo(0);
      repositioning = false;
    }
    if (filters.containsKey(tab)) entries = s.list(f, limit: limit);
    setState(() {});
  }

  void refresh() {
    ref.read(revision.notifier).state++;
    reload();
  }

  void go(int i, {Filter? filter, String title = ''}) {
    if (filter != null) origin = tab;
    tab = i;
    selected = null;
    drill = filter;
    caption = title;
    reload(reset: true);
  }

  void find() {
    go(2);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) focus.requestFocus();
    });
  }

  Future<void> edit([String? id]) async {
    if (busy || !mounted || writing) return;
    writing = true;
    final result = await context.push<String>('/write', extra: id);
    writing = false;
    if (!mounted) return;
    if (result != null) {
      selected = wide ? result : null;
      message(context, '已保存');
    }
    refresh();
  }

  void open(String id) {
    if (wide) {
      setState(() => selected = id);
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => FractionallySizedBox(
        heightFactor: .92,
        child: detail(id, () => Navigator.pop(c)),
      ),
    );
  }

  void escape() {
    if (selected != null) {
      setState(() => selected = null);
    } else if (drill != null) {
      go(origin);
    } else if (tab > 3) {
      go(0);
    } else if (focus.hasFocus) {
      focus.unfocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(revision);
    final width = MediaQuery.sizeOf(context).width;
    final desktop = width >= 760;
    wide = width >= 1100;
    final visible = wide && selected != null && s.get(selected!) != null;
    final content = CustomScrollView(
      controller: scroll,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            desktop ? 32 : 18,
            8,
            desktop ? 32 : 18,
            0,
          ),
          sliver: SliverList.list(
            children: [
              if (sampling != null)
                ListTile(
                  title: const Text('正在采集前台应用 · 15 秒采样'),
                  trailing: TextButton(
                    onPressed: stopSamples,
                    child: const Text('暂停'),
                  ),
                ),
              if (s.vault != null)
                ListTile(
                  leading: const Icon(Icons.lock_open_outlined),
                  title: const Text('加密库 · 已解锁'),
                  trailing: TextButton(
                    onPressed: busy ? null : () => vaultAction(),
                    child: const Text('锁定'),
                  ),
                ),
              if (lib.demo)
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '演示空间 · 数据独立',
                        style: TextStyle(color: Colors.amber),
                      ),
                    ),
                    TextButton(
                      onPressed: busy ? null : toggleDemo,
                      child: const Text('退出演示'),
                    ),
                  ],
                ),
              if (tab == 0)
                ...overview(
                  width -
                          (desktop ? (width >= 1050 ? 196 : 112) : 0) -
                          (visible ? 380 : 0) >=
                      920,
                )
              else if (tab == 3)
                ...footprints()
              else if (tab == 4)
                ...settings()
              else
                ...controls(),
            ],
          ),
        ),
        if (filters.containsKey(tab))
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: desktop ? 32 : 18),
            sliver: SliverList.builder(
              itemCount: entries.length,
              itemBuilder: (c, i) {
                final e = entries[i];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (i == 0 || entries[i - 1]['day'] != e['day'])
                      heading(dateLabel(e['day'])),
                    row(e),
                  ],
                );
              },
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 116)),
      ],
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
            edit(),
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): find,
        const SingleActivator(LogicalKeyboardKey.escape): escape,
      },
      child: Focus(
        autofocus: true,
        child: PopScope(
          canPop: drill == null && tab < 4 && selected == null,
          onPopInvokedWithResult: (ok, _) {
            if (!ok) escape();
          },
          child: Scaffold(
            body: SafeArea(
              child: Row(
                children: [
                  if (desktop)
                    Container(
                      width: width >= 1050 ? 196 : 112,
                      color: surface,
                      child: ListView(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 24,
                        ),
                        children: [
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            children: [
                              Image.asset(mark, width: 42, height: 42),
                              if (width >= 1050)
                                const Text(
                                  'Orbit',
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 36),
                          for (int i = 0; i < sections.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Material(
                                color: tab == i
                                    ? const Color(0xff243546)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(12),
                                child: InkWell(
                                  onTap: busy ? null : () => go(i),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 14,
                                    ),
                                    child: Wrap(
                                      alignment: WrapAlignment.center,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      spacing: 10,
                                      children: [
                                        Icon(
                                          symbols[i],
                                          color: tab == i ? accent : muted,
                                        ),
                                        Text(
                                          sections[i],
                                          style: TextStyle(
                                            color: tab == i ? accent : muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(height: 26),
                          FilledButton(
                            onPressed: busy ? null : () => edit(),
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              minimumSize: const Size(60, 48),
                            ),
                            child: Text(width >= 1050 ? '＋ 新建' : '新建'),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: Column(
                      children: [
                        AppBar(
                          automaticallyImplyLeading: false,
                          leading: drill != null
                              ? BackButton(onPressed: () => go(origin))
                              : !desktop && tab >= 4
                              ? BackButton(onPressed: () => go(0))
                              : null,
                          title: Text(
                            drill != null ? caption : sections[tab],
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          actions: [
                            if (sampling != null)
                              IconButton(
                                tooltip: '正在采集，点击暂停',
                                onPressed: stopSamples,
                                icon: const Icon(
                                  Icons.pause_circle,
                                  color: Colors.amber,
                                ),
                              ),
                            IconButton(
                              onPressed: busy ? null : find,
                              tooltip: '搜索 Ctrl+K',
                              icon: const Icon(Icons.search),
                            ),
                            if (!desktop)
                              IconButton(
                                onPressed: busy ? null : () => go(4),
                                tooltip: '设置',
                                icon: const Icon(Icons.settings_outlined),
                              ),
                            const SizedBox(width: 8),
                          ],
                        ),
                        if (busy) const LinearProgressIndicator(),
                        Expanded(child: content),
                      ],
                    ),
                  ),
                  if (visible)
                    SizedBox(
                      width: 380,
                      child: ColoredBox(
                        color: surface,
                        child: detail(
                          selected!,
                          () => setState(() => selected = null),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            floatingActionButton: desktop || tab >= 4
                ? null
                : FloatingActionButton(
                    onPressed: busy ? null : () => edit(),
                    tooltip: '新建',
                    child: const Icon(Icons.add),
                  ),
            bottomNavigationBar: desktop
                ? null
                : NavigationBar(
                    selectedIndex: tab < 4 ? tab : 0,
                    onDestinationSelected: busy ? null : (i) => go(i),
                    destinations: [
                      for (int i = 0; i < 4; i++)
                        NavigationDestination(
                          icon: Icon(symbols[i]),
                          label: sections[i],
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
