import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'catalog.dart';
import 'import_page.dart';
import 'polling.dart';
import 'search_widgets.dart';
import 'study_page.dart';
import 'study.dart';

void main() => runApp(const OpenTcm());

class OpenTcm extends StatelessWidget {
  const OpenTcm({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: '开源中医助手',
    theme: ThemeData(useMaterial3: true),
    darkTheme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
    home: const Library(),
  );
}

enum Section {
  search('高级搜索', Icons.search),
  formulas('处方库', Icons.menu_book_outlined),
  herbs('中药库', Icons.grass),
  study('今日学习', Icons.school_outlined),
  memory('记忆库', Icons.style_outlined),
  upload('导入助手', Icons.upload_file);

  const Section(this.title, this.icon);
  final String title;
  final IconData icon;
}

class Library extends StatefulWidget {
  const Library({super.key, this.repository});
  final Repository? repository;
  @override
  State<Library> createState() => _LibraryState();
}

class _LibraryState extends State<Library> {
  late final repo = widget.repository ?? Repository();
  bool? firstSync;
  bool interrupted = false;
  String progress = '';

  void reportProgress(Catalog catalog, int count) {
    if (!mounted || firstSync != true) return;
    setState(() => progress = '${catalog.title}已保存 $count 条');
  }

  late final polling = SyncPolling(synchronize);
  late final AppLifecycleListener lifecycle;
  var section = Section.search;
  final visited = {Section.search};
  int revision = 0;

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(
      onResume: polling.resume,
      onInactive: polling.pause,
      onPause: polling.pause,
      onHide: polling.pause,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (mounted && (state == null || state == AppLifecycleState.resumed)) {
        polling.resume();
      }
    });
  }

  bool _checkDefaults = true;
  bool _initialized = false;

  Future<void> ensureDefaults() async {
    if (_initialized || !_checkDefaults) return;
    _initialized = await StudyStore(repo).initializeClassics();
    _checkDefaults = false;
  }

  Future<bool> checkLocalData({required bool afterSync}) async {
    if (firstSync == false) return true;
    bool ready;
    try {
      ready = await repo.hasLocalCatalogs();
    } catch (_) {
      if (mounted) {
        setState(() {
          firstSync = true;
          interrupted = true;
        });
      }
      return false;
    }
    if (!mounted) return false;
    setState(() {
      firstSync = !ready;
      interrupted = afterSync && !ready;
    });
    return !afterSync || ready;
  }

  Future<bool> synchronize() async {
    if (!await checkLocalData(afterSync: false)) return false;
    var ok = true;
    try {
      await ensureDefaults();
    } catch (_) {
      ok = false;
    }
    try {
      await repo.sync(onProgress: firstSync == true ? reportProgress : null);
    } catch (_) {
      ok = false;
    }
    if (!await checkLocalData(afterSync: true)) ok = false;
    if (mounted && repo.takeChanges()) {
      setState(() => revision++);
      _checkDefaults = true;
      try {
        await ensureDefaults();
      } catch (_) {
        ok = false;
      }
    }
    return ok;
  }

  @override
  void dispose() {
    polling.pause();
    lifecycle.dispose();
    unawaited(repo.close());
    super.dispose();
  }

  void select(Section next) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (next == Section.study || next == Section.memory) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => StudyPage(repo, library: next == Section.memory),
        ),
      );
      return;
    }
    if (next == Section.upload) {
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => ImportPage(repo, polling.run)));
      return;
    }
    setState(() {
      section = next;
      visited.add(next);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (firstSync == null) return const Scaffold();
    if (firstSync == true) {
      final theme = Theme.of(context);
      return Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            const ModalBarrier(dismissible: false, color: Colors.black38),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (interrupted)
                              Icon(
                                Icons.cloud_off_outlined,
                                size: 36,
                                color: theme.colorScheme.primary,
                              )
                            else
                              const CircularProgressIndicator(),
                            const SizedBox(height: 20),
                            Text(
                              interrupted ? '首次同步暂时中断' : '正在进行数据库同步',
                              style: theme.textTheme.titleMedium,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              interrupted
                                  ? '请检查网络连接，应用会自动重试并继续下载。'
                                  : '首次使用需要联网下载资料，完成后即可离线查询。',
                              style: theme.textTheme.bodyMedium,
                              textAlign: TextAlign.center,
                            ),
                            if (progress.isNotEmpty) ...[
                              const SizedBox(height: 14),
                              Text(
                                progress,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    final home = section == Section.search;
    return PopScope(
      canPop: home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !home) select(Section.search);
      },
      child: Scaffold(
        appBar: AppBar(
          centerTitle: false,
          leading: home
              ? null
              : BackButton(onPressed: () => select(Section.search)),
          title: Text(section.title),
          actions: [
            PopupMenuButton<Section>(
              tooltip: '菜单',
              icon: const Icon(Icons.menu),
              position: PopupMenuPosition.under,
              onOpened: () => FocusManager.instance.primaryFocus?.unfocus(),
              onSelected: select,
              itemBuilder: (context) => [
                for (final s in Section.values) ...[
                  if (s == Section.study || s == Section.upload)
                    const PopupMenuDivider(),
                  PopupMenuItem(
                    value: s,
                    child: Row(
                      children: [
                        Icon(s.icon),
                        const SizedBox(width: 12),
                        Expanded(child: Text(s.title)),
                        const SizedBox(width: 8),
                        Icon(
                          section == s ? Icons.check : null,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: IndexedStack(
                index: section.index,
                children: [
                  for (final s in Section.values.take(3))
                    if (visited.contains(s))
                      SearchView(
                        key: ValueKey(s),
                        section: s,
                        repo: repo,
                        revision: revision,
                        active: s == section,
                      )
                    else
                      const SizedBox.shrink(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SearchView extends StatefulWidget {
  const SearchView({
    super.key,
    required this.section,
    required this.repo,
    required this.revision,
    required this.active,
  });
  final Section section;
  final Repository repo;
  final int revision;
  final bool active;
  @override
  State<SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends State<SearchView> {
  final input = TextEditingController();
  final scroll = ScrollController();
  final filters = SearchFilters();
  final hits = <Hit>[];
  List<String> words = [];
  Timer? timer;
  int page = 0, total = 0, version = 0, revision = 0;
  bool expanded = false,
      loading = false,
      failed = false,
      ready = false,
      showTop = false;
  bool get advanced => widget.section == Section.search;
  bool get idle => advanced && words.isEmpty;
  Catalog get catalog =>
      widget.section == Section.herbs ? Catalog.tmc : Catalog.prescription;
  String get noun => advanced
      ? '处方/中药'
      : catalog == Catalog.tmc
      ? '中药'
      : '处方';

  @override
  void initState() {
    super.initState();
    scroll.addListener(() {
      final visible = scroll.offset > 600;
      if (visible != showTop) setState(() => showTop = visible);
      if (widget.active &&
          scroll.position.extentAfter < 350 &&
          !loading &&
          !failed &&
          hits.length < total) {
        load();
      }
    });
    load(reset: true);
  }

  @override
  void didUpdateWidget(SearchView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && revision != widget.revision) load(refresh: true);
  }

  @override
  void dispose() {
    timer?.cancel();
    scroll.dispose();
    input.dispose();
    super.dispose();
  }

  Future<void> load({
    bool reset = false,
    bool refresh = false,
    bool preserveOffset = false,
  }) async {
    revision = widget.revision;
    if (reset || refresh) version++;
    if (reset) {
      hits.clear();
      total = page = 0;
      if (!preserveOffset && scroll.hasClients && scroll.offset != 0) {
        scroll.jumpTo(0);
      }
    }
    final id = version;
    setState(() {
      loading = !idle;
      failed = false;
    });
    if (idle) return;
    final pages = refresh && page > 0 ? page : 1;
    try {
      final result = await widget.repo.searchCatalogs(
        advanced ? filters.types : [catalog],
        words,
        advanced ? filters.fields.toList() : ['name'],
        advanced ? {...filters.sources} : sourceNames.keys.toSet(),
        refresh ? 1 : page + 1,
        pages: pages,
      );
      if (!mounted || version != id) return;
      setState(() {
        if (refresh) hits.clear();
        hits.addAll(result.hits);
        ready = result.ready;
        page = refresh ? pages : page + 1;
        total = result.hits.isEmpty ? hits.length : result.total;
        loading = false;
      });
    } catch (_) {
      if (mounted && version == id) {
        setState(() {
          failed = true;
          loading = false;
        });
      }
    }
  }

  void submit({bool live = false}) {
    timer?.cancel();
    final terms = input.text
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty);
    if (!live) FocusScope.of(context).unfocus();
    if (advanced) {
      words = {...words, ...terms}.toList();
      input.clear();
      expanded = false;
    } else {
      words = terms.toSet().toList();
    }
    load(reset: true);
  }

  Widget get searchBox => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 12, 0),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            controller: input,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => submit(),
            onChanged: (_) {
              if (advanced) return;
              timer?.cancel();
              timer = Timer(
                const Duration(milliseconds: 250),
                () => submit(live: true),
              );
            },
            decoration: InputDecoration(
              hintText: advanced ? '搜索处方或中药…' : '搜索$noun名称…',
              hintMaxLines: 1,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: ValueListenableBuilder(
                valueListenable: input,
                builder: (context, value, _) =>
                    value.text.isEmpty && words.isEmpty
                    ? const SizedBox.shrink()
                    : IconButton(
                        tooltip: '清空',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          timer?.cancel();
                          input.clear();
                          words = [];
                          load(reset: true);
                        },
                      ),
              ),
              suffixIconConstraints: const BoxConstraints(
                minWidth: 0,
                minHeight: 0,
              ),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 15),
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: '搜索',
          icon: const Icon(Icons.search),
          onPressed: submit,
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Stack(
      children: [
        Column(
          children: [
            searchBox,
            Expanded(
              child: CustomScrollView(
                controller: scroll,
                primary: false,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (advanced) ...[
                            if (words.isNotEmpty)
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
                            TextButton(
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                foregroundColor:
                                    theme.brightness == Brightness.light
                                    ? Colors.blue.shade800
                                    : Colors.blue.shade200,
                              ),
                              onPressed: () {
                                FocusScope.of(context).unfocus();
                                setState(() => expanded = !expanded);
                              },
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text('高级搜索选项'),
                                  Icon(
                                    expanded
                                        ? Icons.expand_less
                                        : Icons.expand_more,
                                  ),
                                ],
                              ),
                            ),
                            if (expanded)
                              FilterPanel(
                                filters: filters,
                                onChanged: () =>
                                    load(reset: true, preserveOffset: true),
                              ),
                          ],
                          Padding(
                            padding: EdgeInsets.only(
                              top: advanced && !expanded ? 4 : 12,
                              bottom: 16,
                            ),
                            child: Text(
                              !idle && !ready && hits.isEmpty
                                  ? ''
                                  : '共 $total 个$noun',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    sliver: SliverList.builder(
                      itemCount: hits.length,
                      itemBuilder: (_, i) => RecordCard(
                        hits[i],
                        i + 1,
                        words,
                        showType: advanced,
                        onStudy: () =>
                            addToStudy(context, widget.repo, hits[i]),
                      ),
                    ),
                  ),
                  if (hits.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(child: footer()),
                    )
                  else
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 24),
                        child: Center(child: footer()),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (showTop)
          Positioned(
            right: 16,
            bottom: 16,
            child: FloatingActionButton.small(
              heroTag: null,
              tooltip: '返回顶部',
              onPressed: () => scroll.animateTo(
                0,
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOut,
              ),
              child: const Icon(Icons.arrow_upward),
            ),
          ),
      ],
    );
  }

  Widget footer() {
    if (loading) return const CircularProgressIndicator();
    if (failed) {
      return TextButton(
        onPressed: () => load(),
        child: const Text('资料加载失败，点击重试'),
      );
    }
    if (hits.length < total) {
      return TextButton(onPressed: () => load(), child: const Text('加载更多'));
    }
    return Text(hits.isEmpty ? '没有找到相关结果' : '已显示全部资料');
  }
}
