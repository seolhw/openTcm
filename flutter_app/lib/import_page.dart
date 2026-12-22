import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'catalog.dart';
import 'import_data.dart';

class ImportPage extends StatefulWidget {
  const ImportPage(this.repo, this.refresh, {super.key});
  final Repository repo;
  final Future<void> Function() refresh;
  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  final token = TextEditingController(), message = TextEditingController();
  final chat = <(bool, String)>[];
  CsvData? file;
  Catalog type = Catalog.prescription;
  Map<String, int> mapping = {};
  bool busy = false;
  int pending = 0;
  @override
  void initState() {
    super.initState();
    count();
  }

  Future<void> count() async {
    try {
      final n = await widget.repo.pendingCount();
      if (mounted) {
        setState(() => pending = n);
      }
    } catch (_) {
      if (mounted) {
        setState(() => chat.add((false, '无法读取本地上传队列')));
      }
    }
  }

  @override
  void dispose() {
    token.dispose();
    message.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } on FormatException catch (e) {
      chat.add((false, e.message));
    } catch (_) {
      chat.add((false, '操作未完成，请检查文件格式、网络和服务配置。已入队的批次可重试。'));
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  String get secret {
    final s = token.text.trim();
    if (s.isEmpty) {
      throw const FormatException('请先填写导入口令');
    }
    return s;
  }

  Future<void> pick() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv'],
    );
    if (result.isEmpty || !mounted) return;
    final f = result.single;
    if ((await f.length() ?? 0) > 10 * 1024 * 1024) {
      throw const FormatException('文件超过 10 MB，请拆分后导入');
    }
    final parsed = await compute(CsvData.parse, await f.readAsBytes());
    if (!mounted) return;
    file = parsed;
    mapping = {};
    message.clear();
    chat
      ..clear()
      ..add((true, '${f.name} · ${parsed.records.length} 条'))
      ..add((
        false,
        '已读取表头：${parsed.headers.join('、')}。可以补充说明后发送给 DeepSeek，或手动匹配下方字段。',
      ));
  }

  Future<void> ask() async {
    final key = secret;
    final prompt = message.text.trim().isEmpty
        ? '请识别目标表并匹配各列'
        : message.text.trim();
    setState(() => chat.add((true, prompt)));
    final result = await widget.repo.postImport('map', key, {
      'headers': file!.headers,
      'message': prompt,
      'previous': {'collection': type.name, 'mapping': mapping},
    });
    if (!mounted) return;
    type = Catalog.values.byName(result['collection']);
    mapping = Map<String, int>.from(result['mapping']);
    chat.add((false, result['reply'] as String));
    message.clear();
  }

  Future<void> push() async {
    final key = secret;
    var inserted = 0, skipped = 0;
    try {
      await widget.repo.pushPending((id, item) async {
        final response = await widget.repo.postImport('import', key, {
          'collection': item['collection'],
          'rows': item['payload']['rows'],
        });
        inserted += response['inserted'] as int;
        skipped += response['skipped'] as int;
      });
      chat.add((false, '上传完成，新增 $inserted 条，跳过已有记录 $skipped 条。'));
    } finally {
      await count();
      if (mounted) {
        await widget.refresh();
      }
    }
  }

  Future<void> preview() async {
    final p = file!.convert(type, mapping);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('核对${type.title}库导入'),
        content: SizedBox(
          width: 540,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '待提交 ${p.rows.length} 条 · 文件内重复 ${p.duplicates} 条 · 无效 ${p.errors.length} 条',
              ),
              if (p.errors.isNotEmpty)
                Text(
                  '跳过记录（含表头计数）：${p.errors.take(12).join('、')}${p.errors.length > 12 ? '…' : ''}',
                ),
              const Text('仅新增，已有记录会跳过。请先核对名称、剂量及字段。'),
              const Divider(),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: p.rows.length,
                  itemBuilder: (_, i) => Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      '${i + 1}. ${p.rows[i].entries.map((e) => "${type.labels[e.key]}　${e.value}").join("\n")}',
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('返回修改'),
          ),
          FilledButton(
            onPressed: p.rows.isEmpty ? null : () => Navigator.pop(ctx, true),
            child: const Text('确认上传'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (token.text.trim().isEmpty) {
      throw const FormatException('请填写导入口令后再次确认');
    }
    await widget.repo.queueImport(type, p.rows);
    file = null;
    mapping = {};
    await push();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('导入助手')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  '从 CSV 导入知识库',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  '选择 UTF-8 CSV 文件（最大 10 MB）。发送时仅向 DeepSeek 提供表头、说明和字段映射。确认上传后，选中的数据才会写入知识库。',
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: token,
                  enabled: !busy,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: '导入口令',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (pending > 0)
                  OutlinedButton(
                    onPressed: busy ? null : () => run(push),
                    child: Text('继续上传已确认的 $pending 个批次'),
                  ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: busy || pending > 0 ? null : () => run(pick),
                  icon: const Icon(Icons.attach_file),
                  label: Text(file == null ? '选择 CSV' : '更换文件'),
                ),
                for (final (mine, text) in chat)
                  Align(
                    alignment: mine
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Card(
                      color: mine ? const Color(0xffd6ebdf) : Colors.white,
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: SelectableText(text),
                      ),
                    ),
                  ),
                if (file != null) ...[
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: message,
                          enabled: !busy,
                          maxLines: 3,
                          minLines: 1,
                          decoration: const InputDecoration(
                            hintText: '例如，把“方证”列作为主治',
                          ),
                        ),
                      ),
                      IconButton.filled(
                        tooltip: '发送给 DeepSeek',
                        onPressed: busy ? null : () => run(ask),
                        icon: const Icon(Icons.send),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  SegmentedButton<Catalog>(
                    segments: [
                      for (final c in Catalog.values)
                        ButtonSegment(value: c, label: Text('${c.title}库')),
                    ],
                    selected: {type},
                    onSelectionChanged: busy
                        ? null
                        : (s) => setState(() {
                            type = s.first;
                            mapping = {};
                          }),
                  ),
                  for (final f in type.labels.entries)
                    Row(
                      children: [
                        SizedBox(
                          width: 100,
                          child: Text(
                            '${f.value}${f.key == 'effect' ? '' : ' *'}',
                          ),
                        ),
                        Expanded(
                          child: DropdownButton<int>(
                            isExpanded: true,
                            value: mapping[f.key] ?? -1,
                            items: [
                              const DropdownMenuItem(
                                value: -1,
                                child: Text('未匹配'),
                              ),
                              for (final (i, h) in file!.headers.indexed)
                                DropdownMenuItem(
                                  value: i,
                                  child: Text(
                                    '${i + 1}. $h',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: busy
                                ? null
                                : (i) => setState(() {
                                    if (i == null || i < 0) {
                                      mapping.remove(f.key);
                                    } else {
                                      mapping[f.key] = i;
                                    }
                                  }),
                          ),
                        ),
                      ],
                    ),
                  FilledButton(
                    onPressed: busy ? null : () => run(preview),
                    child: const Text('预览并核对'),
                  ),
                ],
                if (busy) const LinearProgressIndicator(),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
