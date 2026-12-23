import 'package:sembast/sembast.dart';

import 'catalog.dart';

enum Recall {
  forgot('忘记了'),
  unsure('模糊'),
  good('记得'),
  easy('熟练');

  const Recall(this.label);
  final String label;
}

const _days = [0, 1, 2, 4, 7, 15, 30, 60, 90];
const whole = 'whole';
const reverse = 'reverse';

Map<String, String> topics(Hit hit) => {
  for (final e in hit.catalog.labels.entries.skip(1))
    if ((hit.row[e.key] as String? ?? '').trim().isNotEmpty) e.key: e.value,
};

String labelFor(Catalog catalog, String field) => switch (field) {
  whole => '整条记忆',
  reverse => '看组成猜方名',
  _ => catalog.labels[field]!,
};

String? answerFor(Hit hit, String field) {
  final available = topics(hit);
  if (field == whole && available.isNotEmpty) {
    return available.entries
        .map((e) => '${e.value}\n${hit.row[e.key]}')
        .join('\n\n');
  }
  if (field == reverse) {
    return available.containsKey('composition')
        ? hit.row['name'] as String
        : null;
  }
  return available.containsKey(field) ? hit.row[field] as String : null;
}

String dayKey(DateTime now) => '${now.year}-${now.month}-${now.day}';

class StudyCard {
  StudyCard(this.key, this.data);
  final String key;
  final Entry data;
  String get group => key.substring(0, key.lastIndexOf(':'));
  Catalog get catalog => Catalog.values.byName(data['catalog']);
  int get id => data['id'];
  String get name => data['name'];
  String get field => data['field'];
  String get label => labelFor(catalog, field);
  int get stage => data['stage'] ?? -1;
  int get count => data['count'] ?? 0;
  int get due => data['due'] ?? 0;
  int next(Recall rating) => switch (rating) {
    Recall.forgot => 0,
    Recall.unsure => (stage - 1).clamp(0, 3),
    Recall.good => (stage + 1).clamp(1, _days.length - 1),
    Recall.easy => (stage + 2).clamp(2, _days.length - 1),
  };
  Duration delay(Recall rating) {
    final level = next(rating);
    if (level == 0) {
      return Duration(minutes: rating == Recall.unsure ? 30 : 10);
    }
    return Duration(days: _days[level]);
  }

  String interval(Recall r) {
    final d = delay(r);
    return d.inDays == 0 ? '${d.inMinutes} 分钟' : '${d.inDays} 天';
  }
}

class StudyPlan {
  StudyPlan(this.all, this.queue, this.due, this.done, this.nextDue);
  final List<StudyCard> all, queue;
  final int due, done;
  final DateTime? nextDue;
}

class StudyStore {
  StudyStore(this.repo);
  final Repository repo;
  static final cards = stringMapStoreFactory.store('study_cards');
  static final days = stringMapStoreFactory.store('study_days');
  static final history = intMapStoreFactory.store('study_history');
  static const dailyLimit = 5;

  static final _defaults = stringMapStoreFactory
      .store('study_settings')
      .record('classics_initialized');

  Stream<void> get initialized async* {
    final db = await repo.db;
    await for (final marker in _defaults.onSnapshot(db)) {
      if (marker != null) {
        yield null;
        return;
      }
    }
  }

  Future<bool> initializeClassics() async {
    final db = await repo.db;
    return db.transaction((txn) async {
      if (await _defaults.exists(txn)) return true;
      final hits = await repo.classics(txn);
      if (hits.length < 100) return false;
      for (final hit in hits) {
        await _add(txn, hit, topics(hit).keys);
      }
      // Commit together so a restart cannot re-add deliberately removed cards.
      await _defaults.put(txn, {'count': hits.length});
      return true;
    });
  }

  Future<int> add(Hit hit, Set<String> selected) async {
    final db = await repo.db;
    return db.transaction((txn) => _add(txn, hit, selected));
  }

  Future<int> _add(Transaction txn, Hit hit, Iterable<String> selected) async {
    var added = 0;
    for (final field in selected) {
      if (answerFor(hit, field) == null) continue;
      final ref = cards.record('${hit.catalog.name}:${hit.row["id"]}:$field');
      if (await ref.exists(txn)) continue;
      await ref.put(txn, {
        'catalog': hit.catalog.name,
        'id': hit.row['id'],
        'name': hit.row['name'],
        'field': field,
        'created': DateTime.now().microsecondsSinceEpoch,
      });
      added++;
    }
    return added;
  }

  Future<void> remove(StudyCard card) async {
    await cards.record(card.key).delete(await repo.db);
  }

  Future<StudyPlan> plan(DateTime now) async {
    final db = await repo.db;
    final today = await days.record(dayKey(now)).get(db);
    final started = Set<String>.from(today?['started'] as List? ?? const []);
    final completed = Set<String>.from(
      today?['completed'] as List? ?? const [],
    );
    final all = (await cards.find(
      db,
      finder: Finder(sortOrders: [SortOrder('created')]),
    )).map((r) => StudyCard(r.key, r.value)).toList();
    final due = <StudyCard>[], fresh = <StudyCard>[];
    DateTime? next;
    for (final card in all) {
      if (card.count == 0) {
        if (started.contains(card.group) || started.length < dailyLimit) {
          started.add(card.group);
          fresh.add(card);
        }
      } else if (card.due <= now.millisecondsSinceEpoch) {
        due.add(card);
      } else {
        final date = DateTime.fromMillisecondsSinceEpoch(card.due);
        if (next == null || date.isBefore(next)) next = date;
      }
    }
    due.sort((a, b) => a.due.compareTo(b.due));
    final queue = [...due, ...fresh];
    return StudyPlan(
      all,
      queue,
      due.length,
      completed.difference(queue.map((c) => c.key).toSet()).length,
      next,
    );
  }

  Future<void> rate(StudyCard card, Recall rating, DateTime now) async {
    final stage = card.next(rating);
    final due = now.add(card.delay(rating));
    final db = await repo.db;
    await db.transaction((txn) async {
      final ref = cards.record(card.key);
      final current = await ref.get(txn);
      if (current == null ||
          (current['count'] ?? 0) != card.count ||
          current['created'] != card.data['created']) {
        return;
      }
      final time = now.millisecondsSinceEpoch;
      await ref.update(txn, {
        'stage': stage,
        'due': due.millisecondsSinceEpoch,
        'last': time,
        'count': card.count + 1,
        'forgot':
            (current['forgot'] as int? ?? 0) +
            (rating == Recall.forgot ? 1 : 0),
      });
      final daily = days.record(dayKey(now));
      final state = await daily.get(txn);
      final started = Set<String>.from(state?['started'] as List? ?? const []);
      if (card.count == 0) started.add(card.group);
      final completed = Set<String>.from(
        state?['completed'] as List? ?? const [],
      )..add(card.key);
      await daily.put(txn, {
        'started': started.toList(),
        'completed': completed.toList(),
      });
      await history.add(txn, {
        'card': card.key,
        'time': time,
        'rating': rating.name,
        'stage': stage,
        'due': due.millisecondsSinceEpoch,
      });
    });
  }
}
