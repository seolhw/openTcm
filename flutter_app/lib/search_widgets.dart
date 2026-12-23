import 'package:material_ui/material_ui.dart';

import 'catalog.dart';

class SearchFilters {
  final selected = Catalog.values.toSet();
  final fields = {for (final c in Catalog.values) ...c.labels.keys};
  final sources = sourceNames.keys.toSet();
  List<Catalog> get types => [
    for (final c in [Catalog.tmc, Catalog.prescription])
      if (selected.contains(c)) c,
  ];
  Map<String, String> get available => {
    for (final c in Catalog.values)
      if (selected.contains(c)) ...c.labels,
  };

  void toggleType(Catalog type, bool checked) {
    if (checked) {
      selected.add(type);
    } else {
      selected.remove(type);
    }
    if (!available.keys.any(fields.contains)) fields.add('name');
  }
}

class FilterPanel extends StatelessWidget {
  const FilterPanel({
    super.key,
    required this.filters,
    required this.onChanged,
  });
  final SearchFilters filters;
  final VoidCallback onChanged;
  Widget choice(
    String label,
    bool checked,
    bool enabled,
    ValueChanged<bool> toggle,
  ) {
    void change(bool? value) {
      toggle(value!);
      onChanged();
    }

    return MergeSemantics(
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: enabled ? () => change(!checked) : null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Checkbox(value: checked, onChanged: enabled ? change : null),
            Flexible(child: Text(label)),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fields = filters.available;
    final active = filters.fields.intersection(fields.keys.toSet());
    Widget heading(String title) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(title, style: Theme.of(context).textTheme.titleSmall),
    );
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            heading('搜索类型'),
            Wrap(
              spacing: 12,
              children: [
                for (final type in [Catalog.tmc, Catalog.prescription])
                  choice(
                    type.title,
                    filters.selected.contains(type),
                    filters.selected.length > 1 ||
                        !filters.selected.contains(type),
                    (v) => filters.toggleType(type, v),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            heading('搜索字段'),
            for (final field in fields.entries)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(field.value),
                value: active.contains(field.key),
                onChanged: active.length == 1 && active.contains(field.key)
                    ? null
                    : (v) {
                        if (v!) {
                          filters.fields.add(field.key);
                        } else {
                          filters.fields.remove(field.key);
                        }
                        onChanged();
                      },
              ),
            const SizedBox(height: 10),
            heading('来源'),
            Wrap(
              spacing: 8,
              children: [
                for (final source in sourceNames.entries)
                  choice(
                    source.value,
                    filters.sources.contains(source.key),
                    filters.sources.length > 1 ||
                        !filters.sources.contains(source.key),
                    (v) {
                      if (v) {
                        filters.sources.add(source.key);
                      } else {
                        filters.sources.remove(source.key);
                      }
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class RecordCard extends StatelessWidget {
  const RecordCard(
    this.hit,
    this.index,
    this.words, {
    super.key,
    required this.showType,
    this.onStudy,
  });
  final Hit hit;
  final int index;
  final List<String> words;
  final bool showType;
  final VoidCallback? onStudy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final row = hit.row;
    final custom = (row['userSource'] as String? ?? '').trim();
    final source = row['source']?.toString() == '3' && custom.isNotEmpty
        ? custom
        : sourceNames[row['source']?.toString()] ?? '未标注';
    final pattern = words.isEmpty
        ? null
        : RegExp(words.map(RegExp.escape).join('|'), caseSensitive: false);
    TextSpan highlight(String text) {
      if (pattern == null) return TextSpan(text: text);
      final spans = <TextSpan>[];
      var start = 0;
      for (final match in pattern.allMatches(text)) {
        spans.add(TextSpan(text: text.substring(start, match.start)));
        spans.add(
          TextSpan(
            text: match[0],
            style: TextStyle(
              backgroundColor: colors.primaryContainer,
              color: colors.onPrimaryContainer,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
        start = match.end;
      }
      spans.add(TextSpan(text: text.substring(start)));
      return TextSpan(children: spans);
    }

    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 20),
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SelectionArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: showType ? 3 : 2,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: '$index. '),
                          highlight(row['name'] as String),
                          TextSpan(
                            text: ' #${row['id']}',
                            style: TextStyle(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.normal,
                            ),
                          ),
                        ],
                      ),
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: showType ? 2 : 1,
                    child: Text(
                      showType ? '${hit.catalog.title} · $source' : source,
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
              for (final field in hit.catalog.labels.entries.skip(1))
                if ((row[field.key] ?? '').toString().isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    field.key == 'composition' ? '组成' : field.value,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text.rich(
                    highlight(row[field.key].toString()),
                    style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
                  ),
                ],
              if (onStudy != null)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: onStudy,
                    icon: const Icon(Icons.add_card_outlined),
                    label: const Text('加入记忆库'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
