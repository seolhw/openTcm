import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'catalog.dart';
import 'polling.dart';
import 'import_page.dart';

void main() => runApp(const OpenTcm());

const ink = Color(0xff174e40);

class OpenTcm extends StatelessWidget {
  const OpenTcm({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Open TCM',
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: ink),
      scaffoldBackgroundColor: const Color(0xfff6f7f2),
      fontFamilyFallback: const [
        'Microsoft YaHei',
        'PingFang SC',
        'Noto Sans SC',
      ],
    ),
    home: const Library(),
  );
}

class Library extends StatefulWidget {
  const Library({super.key});
  @override
  State<Library> createState() => _LibraryState();
}

class _LibraryState extends State<Library> {
  final repo = Repository();
  late final AppLifecycleListener lifecycle;
  bool syncing = false, syncFailed = false, ready = false;
  late final polling = SyncPolling(synchronize);
  Future<bool> synchronize() async {
    if (!ready && mounted) {
      setState(() {
        syncing = true;
      });
    }
    var ok = true;
    try {
      await repo.sync();
    } catch (_) {
      ok = false;
    }
    if (!mounted) return ok;
    final changed = repo.takeChanges();
    if (syncing || syncFailed == ok || changed) {
      setState(() {
        syncing = false;
        syncFailed = !ok;
      });
    }
    if (changed) {
      await load(reset: true, refresh: true);
    }
    return ok;
  }

  final input = TextEditingController();
  final scroll = ScrollController();
  Timer? timer;
  int tab = 0, page = 0, total = 0, version = 0;
  var catalog = Catalog.prescription;
  var fields = Catalog.prescription.labels.keys.toSet();
  List<String> words = [];
  final docs = <Entry>[];
  bool loading = false, failed = false, showTop = false;
  @override
  void initState() {
    super.initState();
    scroll.addListener(() {
      final visible = scroll.offset > 600;
      if (visible != showTop) setState(() => showTop = visible);
      if (scroll.position.extentAfter < 400 &&
          !loading &&
          !failed &&
          docs.length < total) {
        load();
      }
    });
    load(reset: true);
    lifecycle = AppLifecycleListener(
      onResume: polling.resume,
      onInactive: polling.pause,
      onHide: polling.pause,
      onPause: polling.pause,
    );
    polling.resume();
  }

  @override
  void dispose() {
    timer?.cancel();
    polling.pause();
    lifecycle.dispose();
    unawaited(repo.close());
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> load({bool reset = false, bool refresh = false}) async {
    final pages = refresh && page > 0 ? page : 1;
    if (!refresh) timer?.cancel();
    if (reset) {
      version++;
      if (!refresh) docs.clear();
      page = total = 0;
      if (!refresh && scroll.hasClients) scroll.jumpTo(0);
    }
    final id = version;
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      final result = await repo.search(
        catalog,
        words,
        fields.toList(),
        page + 1,
        pages: pages,
      );
      if (!mounted || version != id) return;
      setState(() {
        if (refresh) docs.clear();
        docs.addAll(result.docs);
        ready = result.ready;
        page += pages;
        total = result.docs.isEmpty ? docs.length : result.total;
        loading = false;
      });
    } catch (e) {
      if (mounted && version == id) {
        setState(() {
          failed = true;
          loading = false;
        });
      }
    }
  }

  void submit(String value) {
    final parts = value.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty);
    words = tab == 0 ? {...words, ...parts}.toList() : parts.toSet().toList();
    if (tab == 0) input.clear();
    load(reset: true);
  }

  void change(int index, Catalog next) {
    tab = index;
    catalog = next;
    fields = index == 0 ? next.labels.keys.toSet() : {'name'};
    input.clear();
    words = [];
    load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final advanced = tab == 0;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: ink,
        foregroundColor: Colors.white,
        title: const Row(
          children: [
            Icon(Icons.spa_outlined),
            SizedBox(width: 10),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Open TCM',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '导入助手',
            icon: const Icon(Icons.upload_file),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => ImportPage(repo, polling.run)),
            ),
          ),
          TextButton.icon(
            onPressed: syncing ? null : polling.run,
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              disabledForegroundColor: Colors.white70,
            ),
            icon: Icon(syncFailed ? Icons.cloud_off : Icons.sync, size: 18),
            label: Text(
              syncing
                  ? '同步中'
                  : syncFailed
                  ? '重试同步'
                  : '已同步',
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) {
          if (i != tab) change(i, i == 2 ? Catalog.tmc : Catalog.prescription);
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.search), label: '高级搜索'),
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            label: '方剂库',
          ),
          NavigationDestination(icon: Icon(Icons.grass), label: '中药库'),
        ],
      ),
      floatingActionButton: showTop
          ? FloatingActionButton.small(
              tooltip: '返回顶部',
              onPressed: () => scroll.animateTo(
                0,
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOut,
              ),
              child: const Icon(Icons.arrow_upward),
            )
          : null,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: ListView.builder(
            controller: scroll,
            padding: const EdgeInsets.all(16),
            itemCount: docs.length + 2,
            itemBuilder: (context, i) {
              if (i == 0) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (advanced)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: SegmentedButton<Catalog>(
                          segments: [
                            for (final c in Catalog.values)
                              ButtonSegment(value: c, label: Text(c.title)),
                          ],
                          selected: {catalog},
                          onSelectionChanged: (s) => change(0, s.first),
                        ),
                      ),
                    TextField(
                      controller: input,
                      textInputAction: TextInputAction.search,
                      onSubmitted: submit,
                      onChanged: (s) {
                        if (advanced) return;
                        timer?.cancel();
                        timer = Timer(
                          const Duration(milliseconds: 250),
                          () => submit(s),
                        );
                      },
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        hintText: advanced
                            ? '输入关键词，空格分隔'
                            : '搜索${catalog.title}名称',
                        prefixIcon: IconButton(
                          tooltip: '搜索',
                          icon: const Icon(Icons.search),
                          onPressed: () => submit(input.text),
                        ),
                        suffixIcon: IconButton(
                          tooltip: '清空',
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            input.clear();
                            words = [];
                            load(reset: true);
                          },
                        ),
                      ),
                    ),
                    if (advanced) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        children: [
                          FilterChip(
                            label: const Text('全部'),
                            selected: fields.length == catalog.labels.length,
                            onSelected: (_) {
                              fields = catalog.labels.keys.toSet();
                              load(reset: true);
                            },
                          ),
                          for (final f in catalog.labels.entries)
                            FilterChip(
                              label: Text(f.value),
                              selected: fields.contains(f.key),
                              onSelected: (on) {
                                if (on) {
                                  fields.add(f.key);
                                } else if (fields.length > 1) {
                                  fields.remove(f.key);
                                }
                                load(reset: true);
                              },
                            ),
                        ],
                      ),
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final word in words)
                            InputChip(
                              label: Text(word),
                              onDeleted: () {
                                words.remove(word);
                                load(reset: true);
                              },
                            ),
                        ],
                      ),
                    ],
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Text(
                        '${catalog.title}库    /    共 $total 条',
                        style: const TextStyle(
                          color: ink,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                );
              }
              if (i <= docs.length) {
                return RecordCard(catalog, docs[i - 1], words);
              }
              if (loading) {
                return const Center(child: CircularProgressIndicator());
              }
              if (failed) {
                return TextButton(
                  onPressed: () => load(),
                  child: const Text('资料加载失败，点击重试'),
                );
              }
              if (docs.length < total) {
                return TextButton(
                  onPressed: () => load(),
                  child: const Text('加载更多'),
                );
              }
              if (!ready && total == 0) {
                return Center(
                  child: Text(syncing ? '正在同步数据库…' : '尚未完成首次同步，请联网后重试'),
                );
              }
              return Center(
                child: Text(total == 0 ? '未找到结果，请调整关键词或搜索范围' : '已显示全部资料'),
              );
            },
          ),
        ),
      ),
    );
  }
}

class RecordCard extends StatelessWidget {
  const RecordCard(this.catalog, this.row, this.words, {super.key});
  final Catalog catalog;
  final Entry row;
  final List<String> words;
  Widget highlight(String value, {bool title = false}) {
    final style = TextStyle(
      fontSize: title ? 20 : 15,
      height: 1.6,
      fontWeight: title ? FontWeight.bold : FontWeight.normal,
      color: title ? ink : const Color(0xff313d38),
    );
    if (words.isEmpty) return Text(value, style: style);
    final spans = <TextSpan>[];
    var start = 0;
    for (final m in RegExp(
      words.map(RegExp.escape).join('|'),
      caseSensitive: false,
    ).allMatches(value)) {
      spans.add(TextSpan(text: value.substring(start, m.start)));
      spans.add(
        TextSpan(
          text: m[0],
          style: const TextStyle(backgroundColor: Color(0xffffe6a5)),
        ),
      );
      start = m.end;
    }
    spans.add(TextSpan(text: value.substring(start)));
    return Text.rich(TextSpan(style: style, children: spans));
  }

  @override
  Widget build(BuildContext context) => Card(
    color: Colors.white,
    elevation: 0,
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          highlight(row['name'] ?? '未命名', title: true),
          for (final f in catalog.labels.entries.skip(1))
            if ((row[f.key] ?? '').toString().isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                f.value,
                style: const TextStyle(fontSize: 13, color: Color(0xff57776b)),
              ),
              highlight(row[f.key].toString()),
            ],
        ],
      ),
    ),
  );
}
