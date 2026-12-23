import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'catalog.dart';
import 'study.dart';
import 'composition_quiz.dart';

Future<void> addToStudy(BuildContext context, Repository repo, Hit hit) async {
  final fields = topics(hit);
  final selected = fields.keys.toSet();
  if (fields.isEmpty) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('这条资料还没有可学习的内容')));
    return;
  }
  final ok = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(hit.row['name'], style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text('每个勾选项生成一张卡。重复添加会保留原进度。'),
              for (final field in [
                ...fields.keys,
                if (fields.containsKey('composition')) reverse,
                whole,
              ])
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(labelFor(hit.catalog, field)),
                  value: selected.contains(field),
                  onChanged: (v) => update(() {
                    if (v != true) {
                      selected.remove(field);
                      return;
                    }
                    if (field == whole) {
                      selected.clear();
                    } else {
                      selected.remove(whole);
                    }
                    selected.add(field);
                  }),
                ),
              FilledButton(
                onPressed: selected.isEmpty
                    ? null
                    : () => Navigator.pop(ctx, true),
                child: Text('加入记忆库 · ${selected.length} 张'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    final n = await StudyStore(repo).add(hit, selected);
    if (!context.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(n == 0 ? '所选卡片已在记忆库' : '已加入 $n 张卡片'),
          action: SnackBarAction(
            label: '去学习',
            onPressed: () {
              if (context.mounted) {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => StudyPage(repo)),
                );
              }
            },
          ),
        ),
      );
  } catch (_) {
    if (context.mounted) {
      messenger.showSnackBar(const SnackBar(content: Text('无法保存卡片，请重试')));
    }
  }
}

String _when(DateTime date) {
  String pad(int n) => n.toString().padLeft(2, '0');
  return '${date.month}月${date.day}日 ${pad(date.hour)}:${pad(date.minute)}';
}

class StudyPage extends StatefulWidget {
  const StudyPage(this.repo, {super.key, this.library = false});
  final Repository repo;
  final bool library;
  @override
  State<StudyPage> createState() => _StudyPageState();
}

class _StudyPageState extends State<StudyPage> {
  late final store = StudyStore(widget.repo);
  late final AppLifecycleListener lifecycle;
  late bool library = widget.library;
  StudyPlan? plan;
  StudyCard? card;
  final skipped = <String>{};
  Hit? hit;
  Timer? timer;
  late final StreamSubscription<void> defaults;
  bool refreshPending = false;
  CompositionQuiz? quiz;
  List<String>? alternatives;

  Future<CompositionQuiz?> questionFor(StudyCard? item, Entry? row) async {
    if (item?.field != 'composition' || row?['composition'] == null) {
      return null;
    }
    if (alternatives == null) {
      final other = await widget.repo.search(
        Catalog.prescription,
        [],
        [],
        1,
        pages: 4,
      );
      alternatives = other.docs
          .map((d) => d['composition'])
          .whereType<String>()
          .toList();
    }
    return CompositionQuiz.make(row!['composition'], alternatives!);
  }

  bool revealed = false, busy = false, failed = false;

  @override
  void initState() {
    super.initState();
    defaults = store.initialized.listen((_) {
      if (!mounted || card != null) return;
      if (busy) {
        refreshPending = true;
      } else {
        load();
      }
    }, onError: (Object _) {});
    lifecycle = AppLifecycleListener(
      onResume: () {
        if (card == null) load();
      },
    );
    load();
  }

  @override
  void dispose() {
    defaults.cancel();
    lifecycle.dispose();
    timer?.cancel();
    super.dispose();
  }

  Future<void> load({
    bool study = false,
    StudyCard? practiceCard,
    Recall? rating,
    StudyCard? remove,
  }) async {
    if (busy) return;
    timer?.cancel();
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      if (rating != null) await store.rate(card!, rating, DateTime.now());
      if (remove != null) await store.remove(remove);
      final now = DateTime.now();
      final p = await store.plan(now);
      final next =
          practiceCard ??
          (study
              ? p.queue.where((item) => !skipped.contains(item.key)).firstOrNull
              : null);
      if (next == null) skipped.clear();
      final row = next == null
          ? null
          : await widget.repo.localRecord(next.catalog, next.id);
      final question = await questionFor(next, row);
      if (!mounted) return;
      setState(() {
        quiz = question;
        plan = p;
        card = next;
        revealed = false;
        hit = next == null || row == null
            ? null
            : (catalog: next.catalog, row: row);
      });
      if (next == null) {
        final midnight = DateTime(now.year, now.month, now.day + 1);
        final wake = p.nextDue != null && p.nextDue!.isBefore(midnight)
            ? p.nextDue!
            : midnight;
        timer = Timer(wake.difference(DateTime.now()), () {
          if (mounted) load();
        });
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => busy = false);
      if (mounted && refreshPending && card == null) {
        refreshPending = false;
        unawaited(load());
      }
    }
  }

  Future<void> removeCard(StudyCard item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('移除记忆卡？'),
        content: Text('${item.name} · ${item.label}\n将移除这张卡的学习进度，保留知识库原文。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await load(remove: item, study: !library && card != null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = plan;
    return PopScope(
      canPop: card == null && !busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !busy && card != null) load();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(library ? '记忆库' : '今日学习'),
          leading: card == null
              ? null
              : BackButton(onPressed: busy ? null : () => load()),
          actions: [
            if (card == null)
              TextButton(
                onPressed: busy
                    ? null
                    : () => setState(() => library = !library),
                child: Text(library ? '今日学习' : '记忆库'),
              ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: failed
                  ? FilledButton(
                      onPressed: () => load(),
                      child: const Text('读取学习进度失败，重试'),
                    )
                  : p == null
                  ? const CircularProgressIndicator()
                  : card != null
                  ? practice(p, card!)
                  : p.all.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(28),
                        child: Text(
                          '记忆库还是空的\n\n在中药或方剂下点击「加入记忆库」，选择要学习的内容。',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : library
                  ? collection(p)
                  : dashboard(p),
            ),
          ),
        ),
      ),
    );
  }

  Widget collection(StudyPlan p) => ListView.builder(
    key: const PageStorageKey('memory-list'),
    padding: const EdgeInsets.all(12),
    itemCount: p.all.length,
    itemBuilder: (_, i) {
      final c = p.all[i];
      final status = c.count == 0
          ? '未学习'
          : c.due <= DateTime.now().millisecondsSinceEpoch
          ? '待复习'
          : '下次 ${_when(DateTime.fromMillisecondsSinceEpoch(c.due))}';
      return ListTile(
        onTap: busy ? null : () => load(practiceCard: c),
        title: Text('${c.name} · ${c.label}'),
        subtitle: Text(
          '${c.catalog.title} #${c.id} · 已学 ${c.count} 次\n$status',
        ),
        trailing: IconButton(
          tooltip: '移除记忆卡',
          onPressed: busy ? null : () => removeCard(c),
          icon: const Icon(Icons.remove_circle_outline),
        ),
      );
    },
  );

  Widget progress(StudyPlan p) {
    final total = p.done + p.queue.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '待复习 ${p.due}　待新学 ${p.queue.length - p.due}　已完成 ${p.done}',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 14),
        LinearProgressIndicator(
          value: total == 0 ? 1 : p.done / total,
          minHeight: 7,
          borderRadius: BorderRadius.circular(8),
        ),
      ],
    );
  }

  Widget dashboard(StudyPlan p) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card.filled(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  p.queue.isEmpty ? '当前任务已完成' : '还有 ${p.queue.length} 张卡片',
                  style: theme.textTheme.headlineSmall,
                ),
                const SizedBox(height: 22),
                progress(p),
                const SizedBox(height: 24),
                if (p.queue.isNotEmpty)
                  FilledButton.icon(
                    onPressed: busy ? null : () => load(study: true),
                    icon: const Icon(Icons.play_arrow),
                    label: Text(p.done == 0 ? '开始学习' : '继续学习'),
                  )
                else if (p.nextDue != null)
                  Text('下次复习　${_when(p.nextDue!)}'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          '每天新学最多 ${StudyStore.dailyLimit} 条资料，优先复习到期卡片。每次评价后自动保存，可随时退出。',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 20),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.style_outlined),
          title: Text('全部 ${p.all.length} 张卡片'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => setState(() => library = true),
        ),
      ],
    );
  }

  Widget practice(StudyPlan p, StudyCard c) {
    final theme = Theme.of(context);
    final current = hit;
    final answer = current == null ? null : answerFor(current, c.field);
    if (current == null || answer == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${c.name} · ${c.label}\n本地资料缺失，请稍后重试。',
              textAlign: TextAlign.center,
            ),
            TextButton(
              onPressed: () => load(practiceCard: c),
              child: const Text('重试'),
            ),
            if (!library && p.queue.length > skipped.length + 1)
              TextButton(
                onPressed: busy
                    ? null
                    : () {
                        skipped.add(c.key);
                        load(study: true);
                      },
                child: const Text('先学下一张'),
              ),
            TextButton(
              onPressed: () => removeCard(c),
              child: const Text('移除记忆卡'),
            ),
          ],
        ),
      );
    }
    final q = quiz;
    final question = switch (c.field) {
      'composition' when q != null =>
        q.fullText ? '哪一段是该方的组成原文？（单选）' : '选出原方中的所有药物（多选，不考剂量）',
      reverse => '这组药物出自哪首方剂？',
      whole => '请回忆${topics(current).values.join("、")}',
      _ => '请回忆${c.label}',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        children: [
          if (library) const Text('自由练习 · 不改变复习进度') else progress(p),
          Expanded(
            child: ListView(
              key: ValueKey((c.key, revealed)),
              padding: const EdgeInsets.symmetric(vertical: 24),
              children: [
                Text(
                  '${c.catalog.title} · ${c.label}　#${c.id}',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  c.field == reverse
                      ? current.row['composition']
                      : current.row['name'],
                  style: c.field == reverse
                      ? theme.textTheme.titleMedium
                      : theme.textTheme.headlineMedium,
                ),
                const SizedBox(height: 12),
                if (!revealed || q == null)
                  Text(question, style: theme.textTheme.titleMedium),
                if (q != null && !revealed) ...[
                  const SizedBox(height: 16),
                  if (q.fullText)
                    for (final option in q.options)
                      Card.outlined(
                        child: ListTile(
                          selected: q.selected.contains(option),
                          leading: Icon(
                            q.selected.contains(option)
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                          ),
                          title: Text(option),
                          onTap: () => setState(() => q.toggle(option)),
                        ),
                      )
                  else
                    Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      children: [
                        for (final option in q.options)
                          FilterChip(
                            label: Text(option),
                            selected: q.selected.contains(option),
                            onSelected: (_) => setState(() => q.toggle(option)),
                          ),
                      ],
                    ),
                ],
                if (q != null && revealed) ...[
                  Card.filled(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        q.feedback,
                        style: theme.textTheme.titleMedium?.copyWith(
                          height: 1.6,
                        ),
                      ),
                    ),
                  ),
                  if (q.fullText &&
                      q.selected.isNotEmpty &&
                      !q.answers.contains(q.selected.first))
                    Text('你的选择\n${q.selected.first}'),
                  const SizedBox(height: 16),
                  Text('原方组成', style: theme.textTheme.titleSmall),
                ],
                if (revealed) ...[
                  const Divider(height: 40),
                  SelectableText(
                    answer,
                    style: theme.textTheme.bodyLarge?.copyWith(height: 1.65),
                  ),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('查看完整资料'),
                    children: [
                      ListTile(
                        title: Text(current.row['name']),
                        subtitle: Text(answerFor(current, whole)!),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (!revealed && q != null)
            Row(
              children: [
                TextButton(
                  onPressed: busy
                      ? null
                      : () => setState(() {
                          q.selected.clear();
                          revealed = true;
                        }),
                  child: const Text('想不起来'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: busy || q.selected.isEmpty
                        ? null
                        : () => setState(() => revealed = true),
                    child: const Text('提交答案'),
                  ),
                ),
              ],
            )
          else if (!revealed)
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: busy ? null : () => setState(() => revealed = true),
                child: const Text('显示答案'),
              ),
            )
          else if (library)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                TextButton(
                  onPressed: busy ? null : () => load(practiceCard: c),
                  child: const Text('再练一次'),
                ),
                FilledButton(
                  onPressed: busy ? null : () => load(),
                  child: const Text('返回记忆库'),
                ),
              ],
            )
          else
            LayoutBuilder(
              builder: (_, box) {
                final columns =
                    box.maxWidth < 320 ||
                        MediaQuery.textScalerOf(context).scale(14) > 17
                    ? 2
                    : 4;
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final r in Recall.values)
                      SizedBox(
                        width: (box.maxWidth - (columns - 1) * 8) / columns,
                        child: FilledButton.tonal(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              vertical: 10,
                              horizontal: 2,
                            ),
                          ),
                          onPressed: busy
                              ? null
                              : () => load(study: true, rating: r),
                          child: Column(
                            children: [
                              Text(r.label),
                              Text(
                                c.interval(r),
                                style: theme.textTheme.labelSmall,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}
