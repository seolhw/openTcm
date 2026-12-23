import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'catalog.dart';
import 'import_data.dart';

class Attachment {
  final String name;
  final CsvData? data;
  final String? source;
  const Attachment.csv(this.name, CsvData this.data) : source = null;
  const Attachment.text(this.name, String this.source) : data = null;

  static Attachment decode(String name, Uint8List bytes) {
    if (name.toLowerCase().endsWith('.csv')) {
      return Attachment.csv(name, CsvData.parse(bytes));
    }
    String text;
    try {
      text = utf8.decode(bytes).trim();
    } on FormatException {
      throw const FormatException('请将文本保存为 UTF-8 编码后重试。');
    }
    if (text.isEmpty || text.contains('\x00')) {
      throw const FormatException('请选择非空的纯文本文件。');
    }
    if (text.length > 12000) {
      throw const FormatException('纯文本最多 12000 字，请分批发送。');
    }
    return Attachment.text(name, text);
  }
}

Future<Attachment?> pickFile() async {
  final result = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['csv', 'txt', 'md', 'tsv', 'json', 'log'],
  );
  if (result.isEmpty) return null;
  final f = result.single;
  if ((await f.length() ?? 0) > 10 * 1024 * 1024) {
    throw const FormatException('文件超过 10 MB，请拆分后导入');
  }
  return compute(_decodeFile, (f.name, await f.readAsBytes()));
}

Attachment _decodeFile((String, Uint8List) input) =>
    Attachment.decode(input.$1, input.$2);

class ImportPage extends StatefulWidget {
  const ImportPage(this.repo, this.refresh, {super.key, this.pick = pickFile});
  final Repository repo;
  final Future<void> Function() refresh;
  final Future<Attachment?> Function() pick;
  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  final message = TextEditingController();
  final scroll = ScrollController();
  final chat = <(bool, String)>[
    (
      false,
      '你好，我是导入助手。你可以直接粘贴一条或多条资料，也可以发送 TXT 或 CSV 文件。每次请只发中药或方剂中的一类。也可以发送“删除 青云草”，查找并删除自建资料。\n\n中药请提供名称、性味、归经。方剂请提供名称、药物组成、主治，也可以附上功效。可注明用户来源，例如“来源：内部讲义”，未提供时默认标为“用户自建”。多条建议分行。\n\n我会整理字段，缺少信息时会向你提问。你可以继续修改，点击「确认上传」后才会写入。\n\n纯文本和对话会发给 DeepSeek，请勿包含个人隐私。每批最多 12000 字、100 条。CSV 只发送表头和说明。',
    ),
  ];
  final history = <Entry>[];
  Attachment? draft, active;
  String batchSource = '';
  bool supportsSource = false;
  List<Entry> extracted = [];
  Catalog? type;
  Map<String, int> mapping = {};
  Preview? preview;
  String? working;
  int pending = 0;
  bool get busy => working != null;

  @override
  void initState() {
    super.initState();
    count();
  }

  Future<void> count() async {
    try {
      final n = await widget.repo.pendingCount();
      if (mounted) setState(() => pending = n);
    } catch (_) {
      if (mounted) setState(() => chat.add((false, '无法读取本地上传队列')));
    }
  }

  @override
  void dispose() {
    message.dispose();
    scroll.dispose();
    super.dispose();
  }

  void latest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
    });
  }

  Future<void> run(String status, Future<void> Function() action) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() => working = status);
    latest();
    try {
      await action();
    } on FormatException catch (e) {
      chat.add((false, e.message));
    } catch (_) {
      chat.add((false, '操作未完成，请检查文件或网络。可重新发送说明，已确认的批次可继续上传。'));
    } finally {
      if (mounted) {
        setState(() => working = null);
        latest();
      }
    }
  }

  void resetBatch() {
    active = null;
    preview = null;
    type = null;
    mapping = {};
    extracted = [];
    batchSource = '';
    supportsSource = false;
    history.clear();
  }

  final candidates = <Hit>[];
  String deletionQuery = '';
  int deletionPage = 0;
  bool moreMatches = false;

  static final deleteCommand = RegExp(
    r'^(?:请)?(?:帮我)?(?:删除|删掉|移除)[：:\s]*(.*)$',
    dotAll: true,
  );

  Future<void> lookupDeletion(String text, {bool more = false}) async {
    if (!more) {
      message.clear();
      candidates.clear();
      moreMatches = false;
      deletionPage = 0;
      deletionQuery = deleteCommand.firstMatch(text)!.group(1)!.trim();
      chat.add((true, text));
      if (active != null || draft != null) {
        chat.add((false, '请先结束当前导入或移除附件，再单独发送删除请求。'));
        return;
      }
    }
    final found = await widget.repo.searchCatalogs(
      Catalog.values,
      deletionQuery.isEmpty ? [] : [deletionQuery],
      ['name', 'userSource'],
      {'3'},
      deletionPage + 1,
    );
    deletionPage++;
    candidates.addAll(found.hits);
    moreMatches = found.hits.isNotEmpty && candidates.length < found.total;
    if (!more) {
      chat.add((
        false,
        found.total == 0
            ? '没有找到匹配的自建资料。可发送“删除 名称”或“删除 来源”重新查询。'
            : '找到 ${found.total} 条自建资料。请选择一条核对，确认后才会从共享数据库删除。',
      ));
    }
  }

  String description(Hit h) {
    final source = (h.row['userSource'] as String? ?? '').trim();
    return '${h.catalog.title} · ${h.row["name"]} #${h.row["id"]}\n来源　${source.isEmpty ? "用户自建" : source}';
  }

  Future<void> confirmRemoval(Hit h) async {
    String email = '', password = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('确认删除共享资料？'),
          scrollable: true,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(description(h), style: Theme.of(ctx).textTheme.titleMedium),
              for (final f in h.catalog.labels.entries.skip(1))
                if ((h.row[f.key] ?? '') != '')
                  Text('${f.value}　${h.row[f.key]}'),
              const SizedBox(height: 16),
              Text(
                '所有设备同步后都会移除这条记录，无法撤销。请使用后台账号确认。',
                style: TextStyle(color: Theme.of(ctx).colorScheme.error),
              ),
              TextField(
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: '后台邮箱'),
                onChanged: (v) => update(() => email = v.trim()),
              ),
              TextField(
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: '后台密码'),
                onChanged: (v) => update(() => password = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
              ),
              onPressed: email.isEmpty || password.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('确认删除'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await run('正在删除', () async {
      try {
        await widget.repo.deleteImported(h, email, password);
        candidates.clear();
        moreMatches = false;
        chat.add((
          false,
          '已从共享数据库删除「${h.row["name"]}」#${h.row["id"]}。各设备将在同步后移除该记录。',
        ));
      } on FormatException {
        rethrow;
      } catch (_) {
        chat.add((false, '未收到删除结果，请稍后重新查询。'));
      } finally {
        password = '';
        if (mounted) await widget.refresh();
      }
    });
  }

  Future<void> send() async {
    final text = message.text.trim();
    if (deleteCommand.hasMatch(text)) {
      await lookupDeletion(text);
      return;
    }
    candidates.clear();
    moreMatches = false;
    final pasted = draft == null && active == null;
    if (pasted && text.length > 12000) {
      throw const FormatException('纯文本最多 12000 字，请分批发送。');
    }
    if (!pasted && text.length > 2000) {
      throw const FormatException('补充说明最多 2000 字。若要导入另一批资料，请点击「新一批」。');
    }
    final attachment = draft;
    if (attachment != null || pasted) {
      resetBatch();
      active = attachment ?? Attachment.text('粘贴文本', text);
      draft = null;
    }
    final current = active!;
    final prompt = pasted || text.isEmpty ? '请识别中药或方剂并匹配字段。' : text;
    message.clear();
    setState(() {
      preview = null;
      final prefix = attachment == null
          ? ''
          : '${attachment.name} · ${attachment.data != null ? "${attachment.data!.records.length} 条" : "${attachment.source!.length} 字"}\n';
      chat.add((true, pasted ? text : '$prefix$prompt'));
    });
    latest();
    final result = await widget.repo.postImport('map', {
      if (current.source != null)
        'source': current.source
      else
        'headers': current.data!.headers,
      'message': prompt,
      'history': [...history],
      if (type != null)
        'previous': {
          'collection': type!.name,
          if (batchSource.isNotEmpty) 'userSource': batchSource,
          if (current.source != null) 'rows': extracted else 'mapping': mapping,
        },
    });
    if (!mounted) return;
    supportsSource = result['supportsUserSource'] == true;
    batchSource = (result['userSource'] as String? ?? '').trim();
    final reply = result['reply'] as String;
    history.addAll([
      {'role': 'user', 'content': prompt},
      {'role': 'assistant', 'content': reply},
    ]);
    if (history.length > 8) history.removeRange(0, 2);
    if (current.source != null) {
      if (result['collection'] == null) {
        chat.add((false, reply));
        return;
      }
      reviewText(
        Catalog.values.byName(result['collection']),
        (result['rows'] as List).cast<Entry>(),
        reply,
      );
      return;
    }
    await review(
      Catalog.values.byName(result['collection']),
      Map<String, int>.from(result['mapping']),
      reply,
    );
  }

  void applySources(Preview result, List<String> lines) {
    var defaults = 0;
    final labels = <String>{};
    for (final row in result.rows) {
      var value = (row['userSource'] as String? ?? '').trim();
      if (value.isEmpty) value = batchSource;
      if (value.isEmpty) {
        defaults++;
        value = '用户自建';
      }
      row['userSource'] = value;
      labels.add(value);
    }
    if (labels.isNotEmpty) {
      lines.add(
        '用户来源　${labels.take(3).join("、")}${labels.length > 3 ? " 等" : ""}',
      );
    }
    if (defaults > 0) {
      lines.add('有 $defaults 条未提供用户来源，将标注为「用户自建」。如需修改，请在确认前告诉我。');
    }
    if (!supportsSource) {
      lines.add('当前服务器尚未支持用户来源，请更新服务后重新分析，以免丢失出处。');
      return;
    }
    preview = result;
  }

  void reviewText(Catalog target, List<Entry> rows, String reply) {
    extracted = rows;
    type = target;
    final keys = target.importLabels.keys.toList();
    final missing = <String>[];
    final lines = [reply, '\n${target.title}库 · 识别到 ${rows.length} 条'];
    for (final (i, row) in rows.indexed) {
      final absent = keys.where(
        (k) =>
            k != 'userSource' &&
            k != 'effect' &&
            (row[k] as String? ?? '').trim().isEmpty,
      );
      if (absent.isNotEmpty) {
        missing.add(
          '第 ${i + 1} 条的${absent.map((k) => target.labels[k]).join("、")}',
        );
      }
      if (i < 3) {
        lines.add(
          '\n${i + 1}. ${keys.where((k) => k != "effect" || (row[k] ?? "") != "").map((k) => "${target.importLabels[k]}　${(row[k] ?? "").toString().trim().isEmpty ? (k == "userSource" ? "用户自建" : "待补充") : row[k]}").join("\n")}',
        );
      }
    }
    if (rows.length > 3) lines.add('以上展示前 3 条。');
    if (missing.isNotEmpty) {
      lines.add(
        '\n请补充或核对${missing.take(5).join("、")}${missing.length > 5 ? "等共 ${missing.length} 条" : ""}，再一起上传。',
      );
    } else {
      final data = CsvData(keys, [
        for (final row in rows)
          [for (final key in keys) row[key] as String? ?? ''],
      ]);
      final p = data.convert(target, {for (final (i, k) in keys.indexed) k: i});
      if (p.errors.isNotEmpty || p.rows.isEmpty) {
        throw const FormatException('记录格式有误，请补充原文。');
      }
      applySources(p, lines);
      lines.add(
        '\n可上传 ${p.rows.length} 条，重复 ${p.duplicates} 条。请预览全部记录，核对名称、剂量和字段，有误可直接告诉我。',
      );
    }
    chat.add((false, lines.join('\n')));
  }

  Future<void> review(
    Catalog target,
    Map<String, int> fields,
    String reply,
  ) async {
    type = target;
    mapping = fields;
    preview = null;
    final data = active!.data!;
    final lines = [
      reply,
      '\n导入到${target.title}库',
      for (final field in target.importLabels.entries)
        '${field.value}　←　${fields[field.key] == null ? (field.key == "userSource"
                  ? (batchSource.isEmpty ? "用户自建" : batchSource)
                  : field.key == "effect"
                  ? "不导入（可选）"
                  : "待确认") : "${fields[field.key]! + 1}. ${data.headers[fields[field.key]!]}"}',
    ];
    try {
      final p = data.records.length < 100
          ? data.convert(target, fields)
          : await compute(_convert, (data, target, fields));
      applySources(p, lines);
      lines.add(
        '\n可上传 ${p.rows.length} 条，文件内重复 ${p.duplicates} 条，无效 ${p.errors.length} 条。',
      );
      if (p.errors.isNotEmpty) {
        lines.add(
          '无效记录行号（含表头）\n${p.errors.take(12).join("、")}${p.errors.length > 12 ? "…" : ""}',
        );
      }
      lines.add(
        p.rows.isEmpty
            ? '没有可上传的记录，请调整字段或更换文件。'
            : '请核对字段和数据。需要修改时直接告诉我，确认后仅新增记录。',
      );
    } on FormatException catch (e) {
      lines.add('\n${e.message}。请告诉我对应的列名，或手动调整。');
    }
    chat.add((false, lines.join('\n')));
  }

  static Preview _convert((CsvData, Catalog, Map<String, int>) input) =>
      input.$1.convert(input.$2, input.$3);

  Future<void> push() async {
    var inserted = 0, skipped = 0;
    try {
      await widget.repo.pushPending((id, item) async {
        final response = await widget.repo.postImport('import', {
          'collection': item['collection'],
          'rows': item['payload']['rows'],
        });
        inserted += response['inserted'] as int;
        skipped += response['skipped'] as int;
      });
      chat.add((false, '上传完成，新增 $inserted 条，跳过已有记录 $skipped 条。可以发送下一份 CSV 了。'));
    } finally {
      await count();
      if (mounted) await widget.refresh();
    }
  }

  Future<void> confirm() async {
    final rows = preview!.rows;
    chat.add((true, '确认上传到${type!.title}库，共 ${rows.length} 条'));
    await widget.repo.queueImport(type!, rows);
    resetBatch();
    await push();
  }

  void showRows() {
    final rows = preview!.rows;
    final labels = type!.importLabels;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: .8,
        child: SafeArea(
          child: ListView.separated(
            padding: const EdgeInsets.all(20),
            itemCount: rows.length,
            separatorBuilder: (_, _) => const Divider(height: 28),
            itemBuilder: (_, i) => SelectableText(
              '${i + 1}. ${rows[i].entries.map((e) => "${labels[e.key]}　${e.value}").join("\n")}',
            ),
          ),
        ),
      ),
    );
  }

  Future<void> edit() async {
    var target = type ?? Catalog.prescription;
    final fields = {...mapping};
    final headers = active!.data!.headers;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<Catalog>(
                  segments: [
                    for (final c in Catalog.values)
                      ButtonSegment(value: c, label: Text('${c.title}库')),
                  ],
                  selected: {target},
                  onSelectionChanged: (s) => update(() {
                    target = s.first;
                    fields.clear();
                  }),
                ),
                for (final field in target.importLabels.entries)
                  DropdownButtonFormField<int>(
                    key: ValueKey((target, field.key)),
                    decoration: InputDecoration(labelText: field.value),
                    initialValue: fields[field.key] ?? -1,
                    isExpanded: true,
                    items: [
                      const DropdownMenuItem(value: -1, child: Text('未匹配')),
                      for (final (i, h) in headers.indexed)
                        DropdownMenuItem(
                          value: i,
                          child: Text(
                            '${i + 1}. $h',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (i) {
                      if (i == null || i < 0) {
                        fields.remove(field.key);
                      } else {
                        fields[field.key] = i;
                      }
                    },
                  ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('更新字段'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (ok == true && mounted) {
      await run('正在核对数据', () async {
        chat.add((true, '手动调整了字段'));
        await review(target, fields, '已按你的选择更新，请核对。');
      });
    }
  }

  Widget bubble(bool mine, String text) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: mine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          if (!mine) ...[
            CircleAvatar(
              radius: 16,
              backgroundColor: colors.primaryContainer,
              child: Icon(
                Icons.auto_awesome,
                size: 18,
                color: colors.onPrimaryContainer,
              ),
            ),
            const SizedBox(width: 12),
          ] else
            const SizedBox(width: 36),
          Flexible(
            child: Container(
              padding: mine
                  ? const EdgeInsets.symmetric(horizontal: 16, vertical: 12)
                  : const EdgeInsets.only(top: 3),
              decoration: mine
                  ? BoxDecoration(
                      color: colors.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(18),
                    )
                  : null,
              child: SelectableText(
                text,
                style: const TextStyle(fontSize: 16, height: 1.55),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ready = preview?.rows.isNotEmpty == true;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('导入助手'),
          actions: [
            if (active != null && !busy && pending == 0)
              TextButton(
                onPressed: () {
                  setState(() {
                    resetBatch();
                    chat.add((false, '已结束上一批，请发送新的资料。'));
                  });
                  latest();
                },
                child: const Text('新一批'),
              ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                children: [
                  Expanded(
                    child: ListView(
                      controller: scroll,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      children: [
                        for (final (mine, text) in chat) bubble(mine, text),
                        if (busy)
                          Row(
                            children: [
                              const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(working!),
                            ],
                          )
                        else if (pending > 0)
                          OutlinedButton(
                            onPressed: () => run('正在上传', push),
                            child: Text('继续上传已确认的 $pending 个批次'),
                          )
                        else if (candidates.isNotEmpty && draft == null) ...[
                          for (final h in candidates)
                            Card.outlined(
                              child: ListTile(
                                title: Text(description(h)),
                                subtitle: Text(
                                  h.row[h.catalog == Catalog.tmc
                                          ? 'taste'
                                          : 'composition'] ??
                                      '',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => confirmRemoval(h),
                              ),
                            ),
                          if (moreMatches)
                            TextButton(
                              onPressed: () => run(
                                '正在查找',
                                () => lookupDeletion('', more: true),
                              ),
                              child: const Text('查看更多'),
                            ),
                          TextButton(
                            onPressed: () => setState(() {
                              candidates.clear();
                              moreMatches = false;
                              chat.add((false, '已取消删除。'));
                            }),
                            child: const Text('取消删除'),
                          ),
                        ] else if (active != null && draft == null)
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              if (active!.data != null)
                                TextButton(
                                  onPressed: edit,
                                  child: const Text('调整字段'),
                                ),
                              if (ready) ...[
                                OutlinedButton(
                                  onPressed: showRows,
                                  child: const Text('预览数据'),
                                ),
                                ValueListenableBuilder(
                                  valueListenable: message,
                                  builder: (_, value, _) => FilledButton(
                                    onPressed: value.text.trim().isEmpty
                                        ? () => run('正在上传', confirm)
                                        : null,
                                    child: const Text('确认上传'),
                                  ),
                                ),
                              ] else if (preview == null)
                                TextButton(
                                  onPressed: () => run(
                                    deleteCommand.hasMatch(message.text.trim())
                                        ? '正在查找'
                                        : '正在分析字段',
                                    send,
                                  ),
                                  child: const Text('重新分析'),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    child: Material(
                      color: colors.surfaceContainerLow,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                        side: BorderSide(color: colors.outlineVariant),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (draft != null)
                              InputChip(
                                avatar: const Icon(Icons.description_outlined),
                                label: Text(
                                  draft!.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onDeleted: busy
                                    ? null
                                    : () => setState(() => draft = null),
                              ),
                            TextField(
                              controller: message,
                              enabled: !busy && pending == 0,
                              minLines: 1,
                              maxLines: 4,
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                hintText: draft != null
                                    ? '可补充说明，或直接发送…'
                                    : active == null
                                    ? '输入或粘贴中药、方剂资料…'
                                    : '告诉我需要调整的字段…',
                              ),
                            ),
                            Row(
                              children: [
                                TextButton.icon(
                                  onPressed: busy || pending > 0
                                      ? null
                                      : () => run('正在读取文件', () async {
                                          final picked = await widget.pick();
                                          if (picked != null) draft = picked;
                                        }),
                                  icon: const Icon(Icons.attach_file),
                                  label: Text(
                                    active == null && draft == null
                                        ? '选择文件'
                                        : '更换文件',
                                  ),
                                ),
                                if (active == null && draft == null)
                                  IconButton(
                                    tooltip: '查找自建资料并删除',
                                    onPressed: busy || pending > 0
                                        ? null
                                        : () {
                                            final query = message.text.trim();
                                            if (!deleteCommand.hasMatch(
                                              query,
                                            )) {
                                              message.value = TextEditingValue(
                                                text: '删除 $query',
                                                selection:
                                                    TextSelection.collapsed(
                                                      offset: 3 + query.length,
                                                    ),
                                              );
                                            }
                                          },
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                                const Spacer(),
                                ValueListenableBuilder(
                                  valueListenable: message,
                                  builder: (_, value, _) => IconButton.filled(
                                    tooltip:
                                        deleteCommand.hasMatch(
                                          value.text.trim(),
                                        )
                                        ? '查找自建资料'
                                        : '发送给 DeepSeek',
                                    onPressed:
                                        busy ||
                                            pending > 0 ||
                                            (draft == null &&
                                                value.text.trim().isEmpty)
                                        ? null
                                        : () => run(
                                            deleteCommand.hasMatch(
                                                  message.text.trim(),
                                                )
                                                ? '正在查找'
                                                : '正在分析字段',
                                            send,
                                          ),
                                    icon: const Icon(Icons.arrow_upward),
                                  ),
                                ),
                              ],
                            ),
                          ],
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
    );
  }
}
