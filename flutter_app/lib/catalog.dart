import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:sembast/sembast.dart';

import 'local_io.dart' if (dart.library.js_interop) 'local_web.dart';
import 'public_config.dart';

typedef Entry = Map<String, dynamic>;
typedef Results = ({List<Entry> docs, int total, bool ready});
typedef Hit = ({Catalog catalog, Entry row});
typedef SearchPage = ({List<Hit> hits, int total, bool ready});
const sourceNames = {'1': '初始数据库', '2': '经方100首', '3': '用户自建'};

enum Catalog {
  prescription('方剂', {
    'name': '名称',
    'composition': '药物组成',
    'mainIndication': '主治',
    'effect': '功效',
  }),
  tmc('中药', {'name': '名称', 'taste': '性味', 'meridian': '归经'});

  const Catalog(this.title, this.labels);
  final String title;
  final Map<String, String> labels;
}

Entry decodePage(Uint8List bytes) => jsonDecode(utf8.decode(bytes)) as Entry;

class Repository {
  Repository({
    this._database,
    http.Client? client,
    String url = const String.fromEnvironment('TCM_SYNC_URL'),
    String appBaseUrl = const String.fromEnvironment(
      'APP_BASE_URL',
      defaultValue: publicAppOrigin,
    ),
  }) : _client = client ?? http.Client(),
       url = syncBase(appBaseUrl, url);

  static String syncBase(String origin, String override) {
    final base = override.trim().isEmpty
        ? "${origin.trim().replaceFirst(RegExp(r'/+$'), '')}/sync"
        : override
              .trim()
              .replaceFirst(RegExp(r'/snapshot/?$'), '/sync')
              .replaceFirst(RegExp(r'/+$'), '');
    final uri = Uri.parse(base);
    if (uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.scheme != 'https' &&
            !(uri.scheme == 'http' &&
                [
                  'localhost',
                  '127.0.0.1',
                  '10.0.2.2',
                  '::1',
                ].contains(uri.host)))) {
      throw const FormatException('同步服务地址无效，请检查 APP_BASE_URL 或 TCM_SYNC_URL');
    }
    return base;
  }

  final String url;
  final http.Client _client;
  Database? _database;
  Future<Database>? _opening;
  Future<Database> get db async {
    if (_database != null) return _database!;
    try {
      return _database = await (_opening ??= openLocal());
    } finally {
      _opening = null;
    }
  }

  static const limit = 24;
  static final _meta = stringMapStoreFactory.store('sync_meta');
  static final _outbox = stringMapStoreFactory.store('outbox');
  static StoreRef<int, Entry> _store(Catalog c, bool slot) =>
      intMapStoreFactory.store(slot ? 'stage_${c.name}' : c.name);

  Future<Entry?> localRecord(Catalog catalog, int id) async {
    final database = await db;
    return database.transaction((txn) async {
      final meta = await _meta.record(catalog.name).get(txn);
      return _store(catalog, meta?['slot'] == true).record(id).get(txn);
    });
  }

  // Only read a published snapshot. A partial download lives in the other slot.
  Future<List<Hit>> classics(Transaction txn) async {
    const catalog = Catalog.prescription;
    final meta = await _meta.record(catalog.name).get(txn);
    if (meta == null) return [];
    final rows = await _store(catalog, meta['slot'] == true).find(
      txn,
      finder: Finder(
        filter: Filter.or([
          Filter.equals('source', '2'),
          Filter.equals('source', 2),
        ]),
        sortOrders: [SortOrder(Field.key, false)],
      ),
    );
    return [for (final r in rows) (catalog: catalog, row: r.value)];
  }

  Future<bool> hasLocalCatalogs() async {
    final database = await db;
    return database.transaction((txn) async {
      if (await StoreRef<String, String>('meta')
          .record('version')
          .exists(txn)) {
        return true;
      }
      for (final c in Catalog.values) {
        if (!await _meta.record(c.name).exists(txn)) return false;
      }
      return true;
    });
  }

  Future<bool>? _active;
  Future<bool> sync({void Function(Catalog, int)? onProgress}) =>
      _active ??= _pull(onProgress).whenComplete(() {
        _active = null;
      });
  bool _dirty = false;
  bool takeChanges() {
    final result = _dirty;
    _dirty = false;
    return result;
  }

  Future<Entry> _get(String route, [Map<String, String>? query]) async {
    final uri = Uri.parse('$url/$route').replace(queryParameters: query);
    final response = await _client
        .get(uri)
        .timeout(Duration(seconds: route == 'status' ? 10 : 45));
    if (response.statusCode != 200) {
      throw http.ClientException('HTTP ${response.statusCode}');
    }
    return response.bodyBytes.length > 65536
        ? compute(decodePage, response.bodyBytes)
        : decodePage(response.bodyBytes);
  }

  Future<bool> _pull(void Function(Catalog, int)? onProgress) async {
    final database = await db;
    final status = await _get('status');
    var changed = false;
    for (final c in Catalog.values) {
      final remote = status[c.name] as Entry;
      final epoch = remote['epoch'] as String;
      var target = remote['version'] as int;
      final floor = remote['floor'] as int;
      final meta = _meta.record(c.name);
      final progress = _meta.record('partial_${c.name}');
      var local = await meta.get(database);
      var full =
          local == null ||
          local['epoch'] != epoch ||
          (local['version'] as int) < floor;
      while (full || (local!['version'] as int) < target) {
        final saved = full ? await progress.get(database) : null;
        final resume =
            saved != null &&
            saved['epoch'] == epoch &&
            (saved['version'] as int) >= floor;
        final cursor =
            (full ? (resume ? saved['after'] : 0) : local!['version']) as int;
        final data = await _get(full ? 'full' : 'changes', {
          'collection': c.name,
          'limit': '500',
          if (full) 'after': '$cursor' else 'since': '$cursor',
        });
        if (!full && data['reset'] == true) {
          full = true;
          continue;
        }
        if (data['epoch'] != epoch) {
          throw const FormatException('Database changed');
        }
        final version = data['version'] as int;
        final more = data['hasMore'] as bool;
        if (full && version > target) {
          target = version;
        }
        final rows = (data['upserts'] as List).cast<Entry>();
        final deleted = full
            ? <int>[]
            : (data['deletedIds'] as List).cast<int>();
        final batch = <int, Entry>{};
        var last = cursor;
        for (final row in rows) {
          final id = row['id'] as int;
          if ((full && id <= last) ||
              batch.containsKey(id) ||
              row['name'] is! String ||
              c.labels.keys.any(
                (key) =>
                    !row.containsKey(key) ||
                    (row[key] != null && row[key] is! String),
              )) {
            throw const FormatException('Invalid row');
          }
          batch[id] = row;
          last = id;
        }
        if ((full && more && rows.isEmpty) ||
            (!full && version <= cursor) ||
            batch.length + deleted.length > 500) {
          throw const FormatException('Invalid page');
        }
        // Replay changes since the first page, even if writes occurred during bootstrap.
        final baseline = resume ? saved['version'] as int : version;
        final active = local?['slot'] == true;
        final slot = full ? !active : active;
        final next = {'epoch': epoch, 'version': baseline, 'slot': slot};
        int? committed;
        await database.transaction((txn) async {
          if (!mapEquals(await meta.get(txn), local) ||
              (full && !mapEquals(await progress.get(txn), saved))) {
            throw StateError('Another client advanced the cursor');
          }
          final store = _store(c, active);
          final stage = _store(c, !active);
          if (full && !resume) {
            await stage.delete(txn);
          }
          final dest = full ? stage : store;
          if (batch.isNotEmpty) {
            await dest.records(batch.keys).put(txn, batch.values.toList());
          }
          if (deleted.isNotEmpty) {
            await store.records(deleted).delete(txn);
          }
          if (full && onProgress != null) committed = await dest.count(txn);
          if (full && more) {
            await progress.put(txn, {...next, 'after': last});
            return;
          }
          if (full) {
            // Switch stores atomically without re-inserting the downloaded pages.
            await store.delete(txn);
            await progress.delete(txn);
          }
          await meta.put(txn, next);
        });
        if (committed != null) onProgress!(c, committed!);
        if (full && more) {
          continue;
        }
        local = next;
        full = false;
        changed = true;
        _dirty = true;
      }
    }
    return changed;
  }

  Future<Entry> postImport(String route, Entry body) async {
    final uri = Uri.parse('$url/$route');
    if (uri.scheme != 'https' &&
        !['localhost', '127.0.0.1', '10.0.2.2'].contains(uri.host)) {
      throw const FormatException('远程导入需要 HTTPS');
    }
    final response = await _client
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: utf8.encode(jsonEncode(body)),
        )
        .timeout(const Duration(seconds: 60));
    final result = decodePage(response.bodyBytes);
    if (response.statusCode != 200) {
      throw FormatException(result['error'] ?? '导入失败');
    }
    return result;
  }

  Future<void> deleteImported(Hit hit, String email, String password) async {
    final row = hit.row;
    if (row['source']?.toString() != '3' || row['updatedAt'] == null) {
      throw const FormatException('只能删除已同步的用户自建资料');
    }
    final login = await _client
        .post(
          Uri.parse(url).resolve('/api/users/login'),
          headers: {'Content-Type': 'application/json'},
          body: utf8.encode(jsonEncode({'email': email, 'password': password})),
        )
        .timeout(const Duration(seconds: 20));
    if (login.statusCode != 200) {
      throw const FormatException('后台登录失败，请检查账号，稍后重试。');
    }
    final token = decodePage(login.bodyBytes)['token'];
    if (token is! String || token.isEmpty) {
      throw const FormatException('未取得登录凭证，未执行删除。');
    }
    final response = await _client
        .post(
          Uri.parse('$url/delete'),
          headers: {
            'Authorization': 'JWT $token',
            'Content-Type': 'application/json',
          },
          body: utf8.encode(
            jsonEncode({
              'collection': hit.catalog.name,
              'id': row['id'],
              'name': row['name'],
              'updatedAt': row['updatedAt'],
              'confirmed': true,
            }),
          ),
        )
        .timeout(const Duration(seconds: 30));
    if ([404, 405].contains(response.statusCode)) {
      throw const FormatException('当前服务器尚未启用删除接口');
    }
    final result = decodePage(response.bodyBytes);
    if (response.statusCode != 200 ||
        result['deleted'] != true ||
        result['id'] != row['id'] ||
        result['collection'] != hit.catalog.name) {
      throw FormatException(result['error'] ?? '删除结果未知，请重新查询。');
    }
  }

  Future<int> pendingCount() async => _outbox.count(await db);
  Future<void> queueImport(Catalog catalog, List<Entry> rows) async {
    final database = await db;
    final prefix = DateTime.now().microsecondsSinceEpoch;
    await database.transaction((txn) async {
      for (var i = 0; i < rows.length;) {
        var end = i;
        var bytes = 128;
        while (end < rows.length && end - i < 500) {
          final size = utf8.encode(jsonEncode(rows[end])).length + 1;
          if (bytes + size > 4000000) break;
          bytes += size;
          end++;
        }
        if (end == i) throw const FormatException('单条记录超过上传大小限制');
        await _outbox.record('$prefix-${i.toString().padLeft(10, '0')}').add(
          txn,
          {
            'collection': catalog.name,
            'payload': {'rows': rows.sublist(i, end)},
          },
        );
        i = end;
      }
    });
  }

  // Pending submissions have their own keys and survive snapshot replacement.
  Future<void> enqueue(String requestId, Catalog catalog, Entry payload) async {
    await _outbox.record(requestId).add(await db, {
      'collection': catalog.name,
      'payload': payload,
    });
  }

  Future<void> pushPending(Future<void> Function(String, Entry) send) async {
    final database = await db;
    for (final item in await _outbox.find(database)) {
      await send(item.key, item.value);
      await item.ref.delete(database);
    }
  }

  Future<Results> search(
    Catalog catalog,
    List<String> words,
    List<String> fields,
    int page, {
    int pages = 1,
  }) async {
    final result = await searchCatalogs(
      [catalog],
      words,
      fields,
      sourceNames.keys.toSet(),
      page,
      pages: pages,
    );
    return (
      docs: result.hits.map((hit) => hit.row).toList(),
      total: result.total,
      ready: result.ready,
    );
  }

  Future<SearchPage> searchCatalogs(
    List<Catalog> catalogs,
    List<String> words,
    List<String> fields,
    Set<String> sources,
    int page, {
    int pages = 1,
  }) async {
    final terms = words.map((s) => s.toLowerCase()).toList();
    // Selecting all sources also includes imports without a source tag.
    final allSources = sources.containsAll(sourceNames.keys);
    final filter = terms.isEmpty && allSources
        ? null
        : Filter.custom((record) {
            final row = record.value as Entry;
            if (!allSources && !sources.contains(row['source']?.toString())) {
              return false;
            }
            return terms.every(
              (term) => fields.any(
                (key) =>
                    (row[key] as String? ?? '').toLowerCase().contains(term),
              ),
            );
          });
    return (await db).transaction((txn) async {
      final hits = <Hit>[];
      var skip = (page - 1) * limit;
      var total = 0;
      var ready = true;
      for (final catalog in catalogs) {
        final state = await _meta.record(catalog.name).get(txn);
        if (state == null &&
            await StoreRef<String, String>('meta').record('version').get(txn) ==
                null) {
          ready = false;
        }
        final store = _store(catalog, state?['slot'] == true);
        final count = await store.count(txn, filter: filter);
        total += count;
        if (skip >= count) {
          skip -= count;
          continue;
        }
        if (hits.length >= limit * pages) continue;
        final rows = await store.find(
          txn,
          finder: Finder(
            filter: filter,
            offset: skip,
            limit: limit * pages - hits.length,
            sortOrders: [SortOrder(Field.key, false)],
          ),
        );
        hits.addAll(rows.map((r) => (catalog: catalog, row: r.value)));
        skip = 0;
      }
      return (hits: hits, total: total, ready: ready);
    });
  }

  Future<void> close() async {
    _client.close();
    try {
      await _active;
    } catch (_) {}
    await _database?.close();
  }
}
