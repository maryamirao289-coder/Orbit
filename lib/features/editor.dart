import 'dart:io';
import 'dart:convert';
import 'dart:ui' show ImmutableBuffer, ImageDescriptor;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../data/store.dart';

const accent = Color(0xff8dc9ff),
    muted = Color(0xffa5afbe),
    surface = Color(0xff191d24);
const labels = {
  'body': '这一刻，想记下什么？',
  'title': '标题（可空）',
  'place': '地点',
  'city': '城市',
  'country': '国家或地区',
  'lat': '纬度',
  'lon': '经度',
  'project': '项目',
  'tags': '标签（空格分隔）',
  'price': '金额',
  'category': '类别',
};
void message(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text)));
Future<bool> confirm(BuildContext context, String text, String action) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(action),
        scrollable: true,
        content: SelectableText(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;
ImageProvider managed(Store s, String hash, int width) {
  try {
    final ImageProvider original = s.vault == null
        ? FileImage(s.image(hash))
        : MemoryImage(s.bytes(hash));
    return ResizeImage(original, width: width);
  } catch (_) {
    return MemoryImage(Uint8List(0));
  }
}

Widget photo(Store s, String hash, {double size = 76, bool full = false}) =>
    ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image(
        image: managed(s, hash, full ? 2048 : (size * 2).round()),
        width: full ? null : size,
        height: full ? null : size,

        fit: full ? BoxFit.contain : BoxFit.cover,
        errorBuilder: (_, a, b) => SizedBox(
          width: full ? 200 : size,
          height: full ? 200 : size,
          child: const Center(
            child: Tooltip(
              message: '附件缺失或无法读取',
              child: Icon(Icons.broken_image_outlined),
            ),
          ),
        ),
      ),
    );
void preview(BuildContext c, Store s, String hash) => showDialog<void>(
  context: c,
  builder: (ctx) => Dialog.fullscreen(
    backgroundColor: Colors.black,
    child: SafeArea(
      child: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              maxScale: 6,
              child: Center(child: photo(s, hash, full: true)),
            ),
          ),
          const Align(alignment: Alignment.topRight, child: CloseButton()),
        ],
      ),
    ),
  ),
);
Future<DateTime?> calendar(BuildContext c, DateTime d) => showDatePicker(
  context: c,
  initialDate: d,
  firstDate: DateTime(1000),
  lastDate: DateTime(9999, 12, 31),
);

class Editor extends StatefulWidget {
  final Store store;
  final String? id;
  final String? initialKind;
  const Editor(this.store, {super.key, this.id, this.initialKind});
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  late final s = widget.store;
  late final slot = widget.id ?? 'new';
  late final RowData values;
  final fields = <String, TextEditingController>{};
  late final List pictures;
  bool busy = false, recovered = false, dirty = false, failed = false;
  @override
  void initState() {
    super.initState();
    final existing = widget.id == null ? null : s.get(widget.id!);
    final draft = s.draft(slot);
    recovered = dirty = draft != null;
    final local = existing == null ? s.now() : wall(existing);
    values =
        draft ??
        {
          ...?existing,
          'date': day(local),
          'time': hm(local),
          'offset': existing?['offset'] ?? local.timeZoneOffset.inMinutes,
          'star': existing?['star'] ?? 0,
          'kind':
              existing?['kind'] ??
              (types.contains(widget.initialKind)
                  ? widget.initialKind
                  : types.first),
          'currency': existing?['currency'] ?? 'CNY',
          'price': existing?['amount'] == null
              ? ''
              : money(existing!['amount'], existing['currency']),
          'photos': existing?['photos'] ?? [],
        };
    pictures = values['photos'];
    for (final name in labels.keys) {
      fields[name] = TextEditingController(
        text: values[name]?.toString() ?? '',
      );
    }
  }

  @override
  void dispose() {
    for (final f in fields.values) {
      f.dispose();
    }
    super.dispose();
  }

  void changed() {
    dirty = true;
    for (final e in fields.entries) {
      values[e.key] = e.value.text;
    }
    try {
      s.keep(slot, values);
      failed = false;
    } catch (_) {
      failed = true;
    }
    if (mounted) setState(() {});
  }

  Future<void> leave() async {
    if (busy) return;
    if (failed && !await confirm(context, '磁盘写入失败，离开会丢失最近修改。', '仍然离开')) return;
    if (mounted) Navigator.pop(context);
  }

  Future<void> pick() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'],
        allowMultiple: true,
      );
      if (result == null) return;
      for (final f in result.files) {
        final bytes = await File(f.path!).readAsBytes();
        final buffer = await ImmutableBuffer.fromUint8List(bytes);
        try {
          final info = await ImageDescriptor.encoded(buffer);
          info.dispose();
        } finally {
          buffer.dispose();
        }
        pictures.add(s.attach(f.name, bytes));
        changed();
      }
    } catch (_) {
      if (mounted) message(context, '无法读取图片，请检查格式、权限或剩余空间');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void submit() {
    if (busy) return;
    setState(() => busy = true);
    try {
      final data = {...values};
      for (final name in labels.keys) {
        data[name] = name == 'body'
            ? fields[name]!.text
            : fields[name]!.text.trim();
      }
      for (final key in ['lat', 'lon']) {
        final v = data[key] as String;
        final n = double.tryParse(v);
        if (v != '' &&
            (n == null || !n.isFinite || n.abs() > (key == 'lat' ? 90 : 180))) {
          throw const FormatException('请检查经纬度范围');
        }
        data[key] = n;
      }
      if ((data['lat'] == null) != (data['lon'] == null)) {
        throw const FormatException('经纬度需一起填写');
      }
      if (data['place'] == '' &&
          (data['city'] != '' ||
              data['country'] != '' ||
              data['lat'] != null)) {
        data['place'] = data['city'] != ''
            ? data['city']
            : data['country'] != ''
            ? data['country']
            : '${data['lat']}, ${data['lon']}';
      }
      if (data['source']?.startsWith('activity:') == true ||
          data['source']?.startsWith('git:') == true) {
        data['meta'] = jsonEncode({
          ...jsonDecode(data['meta']),
          'corrected': true,
        });
      }
      final start = DateTime.parse("${data['date']}T${data['time']}Z")
          .subtract(Duration(minutes: data['offset']));
      if (data['endUtc'] != null &&
          data['endUtc'] < start.millisecondsSinceEpoch) {
        throw const FormatException('结束时间早于开始时间');
      }
      final id = s.save(data);
      Navigator.pop(context, id);
    } on FormatException catch (e) {
      message(context, e.message);
      setState(() => busy = false);
    } catch (_) {
      message(context, '保存失败，请检查可用空间');
      setState(() => busy = false);
    }
  }

  Widget field(String key, {int lines = 1}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      key: ValueKey(key),
      controller: fields[key],
      autofocus: key == 'body',
      minLines: lines,
      maxLines: lines == 1 ? 1 : null,
      onChanged: (_) => changed(),
      decoration: InputDecoration(
        labelText: labels[key],
        alignLabelWithHint: true,
      ),
    ),
  );
  Widget select(String key, List<String> items) => DropdownButton<String>(
    value: values[key],
    underline: const SizedBox(),
    items: [for (final v in items) DropdownMenuItem(value: v, child: Text(v))],
    onChanged: (v) {
      values[key] = v;
      changed();
    },
  );
  @override
  Widget build(BuildContext context) {
    final date = DateTime.parse(values['date']);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): submit,
        const SingleActivator(LogicalKeyboardKey.escape): leave,
      },
      child: PopScope(
        canPop: !failed && !busy,
        onPopInvokedWithResult: (ok, _) {
          if (!ok && !busy) leave();
        },
        child: Scaffold(
          appBar: AppBar(
            leading: CloseButton(onPressed: leave),
            title: select('kind', types),
            actions: [
              IconButton(
                tooltip: '收藏',
                onPressed: () {
                  values['star'] = 1 - values['star'];
                  changed();
                },
                icon: AnimatedSwitcher(
                  duration: Duration(
                    milliseconds: MediaQuery.disableAnimationsOf(context)
                        ? 0
                        : 220,
                  ),
                  transitionBuilder: (child, a) =>
                      ScaleTransition(scale: a, child: child),
                  child: Icon(
                    values['star'] == 1 ? Icons.star : Icons.star_border,
                    key: ValueKey(values['star']),
                    color: values['star'] == 1
                        ? const Color(0xffffcd80)
                        : muted,
                  ),
                ),
              ),
              FilledButton(
                onPressed: busy ? null : submit,
                child: const Text('保存'),
              ),
              const SizedBox(width: 12),
            ],
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  padding: const EdgeInsets.all(18),
                  children: [
                    if (dirty)
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              failed
                                  ? '草稿写入失败'
                                  : recovered
                                  ? '已恢复草稿'
                                  : '草稿已自动保存',
                              style: TextStyle(
                                color: failed ? Colors.orange : muted,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: busy
                                ? null
                                : () async {
                                    if (await confirm(
                                          context,
                                          '未提交的修改会被清除。',
                                          '丢弃草稿',
                                        ) &&
                                        mounted) {
                                      s.discard(slot);
                                      if (context.mounted) {
                                        Navigator.pop(context);
                                      }
                                    }
                                  },
                            child: const Text('丢弃草稿'),
                          ),
                        ],
                      ),
                    field('body', lines: 4),
                    if (values['kind'] == '技术笔记')
                      const Text(
                        '支持 Markdown、围栏代码块和 [[记录标题]] 双向链接。',
                        style: TextStyle(color: muted),
                      ),
                    if (values['kind'] == '支出') ...[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: field('price')),
                          const SizedBox(width: 16),
                          select('currency', currencies.keys.toList()),
                        ],
                      ),
                      field('category'),
                    ],
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final pic in pictures)
                          if (!pic['mime'].startsWith('image/'))
                            InputChip(
                              label: Text(pic['name']),
                              onDeleted: () {
                                pictures.remove(pic);
                                changed();
                              },
                            )
                          else
                            Stack(
                              children: [
                                InkWell(
                                  onTap: () => preview(context, s, pic['hash']),
                                  child: photo(s, pic['hash'], size: 94),
                                ),
                                Positioned(
                                  right: 0,
                                  top: 0,
                                  child: IconButton.filledTonal(
                                    tooltip: '移除',
                                    onPressed: () {
                                      pictures.remove(pic);
                                      changed();
                                    },
                                    icon: const Icon(Icons.close, size: 16),
                                  ),
                                ),
                              ],
                            ),
                        OutlinedButton.icon(
                          onPressed: busy ? null : pick,
                          icon: const Icon(Icons.add_photo_alternate_outlined),
                          label: const Text('添加照片'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TextButton(
                          onPressed: () async {
                            final t = await calendar(context, date);
                            if (t != null && mounted) {
                              values['date'] = day(t);
                              changed();
                            }
                          },
                          child: Text(values['date']),
                        ),
                        TextButton(
                          onPressed: () async {
                            final t = await showTimePicker(
                              context: context,
                              initialTime: TimeOfDay.fromDateTime(
                                DateTime.parse(
                                  '${values['date']}T${values['time']}',
                                ),
                              ),
                            );
                            if (t != null && mounted) {
                              values['time'] = hm(
                                DateTime(2000, 1, 1, t.hour, t.minute),
                              );
                              changed();
                            }
                          },
                          child: Text(values['time']),
                        ),
                        DropdownButton<int>(
                          value: values['offset'],
                          items: [
                            for (final off in <int>{
                              for (int i = -720; i <= 840; i += 15) i,
                              values['offset'],
                            })
                              DropdownMenuItem(
                                value: off,
                                child: Text('UTC${zone(off)}'),
                              ),
                          ],
                          onChanged: (off) {
                            values['offset'] = off;
                            changed();
                          },
                        ),
                      ],
                    ),
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      initiallyExpanded: widget.id != null || recovered,
                      title: const Text('标题、地点、标签与项目'),
                      children: [
                        field('title'),
                        field('place'),
                        field('tags'),
                        field('project'),
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final p in s.rows(
                              "select name from projects where archived=0 order by name limit 12",
                            ))
                              ActionChip(
                                label: Text(p['name']),
                                onPressed: () {
                                  fields['project']!.text = p['name'];
                                  changed();
                                },
                              ),
                          ],
                        ),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            values['endUtc'] == null
                                ? '设置结束时间'
                                : '结束 · ${DateTime.fromMillisecondsSinceEpoch(values['endUtc'], isUtc: true).add(Duration(minutes: values['offset'])).toString().substring(0, 16)}',
                          ),
                          onTap: () async {
                            final end = await calendar(context, date);
                            if (end == null || !context.mounted) return;
                            final time = await showTimePicker(
                              context: context,
                              initialTime: TimeOfDay.fromDateTime(
                                DateTime.parse(
                                  "${values['date']}T${values['time']}",
                                ),
                              ),
                            );
                            if (time == null || !mounted) return;
                            values['endUtc'] =
                                DateTime.utc(
                                      end.year,
                                      end.month,
                                      end.day,
                                      time.hour,
                                      time.minute,
                                    )
                                    .subtract(
                                      Duration(minutes: values['offset']),
                                    )
                                    .millisecondsSinceEpoch;
                            changed();
                          },
                          trailing: values['endUtc'] == null
                              ? null
                              : IconButton(
                                  tooltip: '移除结束时间',
                                  onPressed: () {
                                    values['endUtc'] = null;
                                    changed();
                                  },
                                  icon: const Icon(Icons.close),
                                ),
                        ),
                        if (Platform.isAndroid)
                          TextButton.icon(
                            icon: const Icon(Icons.my_location),
                            label: const Text('仅获取一次大致位置'),
                            onPressed: () async {
                              if (!await confirm(
                                context,
                                '将请求系统大致位置，系统定位服务可能访问网络。仅写入当前草稿，拒绝时可手填。',
                                '获取一次',
                              )) {
                                return;
                              }
                              try {
                                final v = await const MethodChannel(
                                  'orbit/device',
                                ).invokeListMethod<double>('locate');
                                if (v == null) throw const FormatException();
                                if (!mounted) return;
                                fields['lat']!.text = v[0].toStringAsFixed(5);
                                fields['lon']!.text = v[1].toStringAsFixed(5);
                                changed();
                              } catch (_) {
                                if (context.mounted) {
                                  message(context, '没有获得位置，请手动填写');
                                }
                              }
                            },
                          ),
                        field('city'),
                        field('country'),
                        const Text('坐标 · WGS84（选填）'),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(child: field('lat')),
                            const SizedBox(width: 10),
                            Expanded(child: field('lon')),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
