import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';

import 'catalog.dart';

extension ImportFields on Catalog {
  Map<String, String> get importLabels => {...labels, 'userSource': '用户来源'};
}

class CsvData {
  final List<String> headers;
  final List<List<String>> records;
  CsvData(this.headers, this.records);
  static CsvData parse(Uint8List bytes) {
    if (bytes.length > 10 * 1024 * 1024) {
      throw const FormatException('文件超过 10 MB，请拆分后导入');
    }
    final text = utf8
        .decode(bytes)
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final table = const CsvToListConverter(
      eol: '\n',
      shouldParseNumbers: false,
      allowInvalid: false,
      convertEmptyTo: '',
    ).convert<String>(text);
    if (table.length < 2 || table.first.isEmpty || table.first.length > 100) {
      throw const FormatException('CSV 需要一行表头和至少一行数据，最多 100 列');
    }
    return CsvData(table.first, table.skip(1).toList());
  }

  Preview convert(Catalog c, Map<String, int> mapping) {
    final keys = c.importLabels.keys;
    if (keys.take(3).any((k) => !mapping.containsKey(k))) {
      throw const FormatException('请先匹配所有必填列');
    }
    if (mapping.values.toSet().length != mapping.length) {
      throw const FormatException('同一列不能用于多个字段');
    }
    final rows = <Entry>[];
    final errors = <int>[];
    final seen = <String>{};
    var duplicates = 0;
    for (final (i, row) in records.indexed) {
      if (row.length != headers.length ||
          mapping.values.any(
            (j) =>
                j < 0 ||
                j >= row.length ||
                row[j].length > 50000 ||
                row[j].contains('\x00'),
          ) ||
          keys.take(3).any((k) => row[mapping[k]!].trim().isEmpty)) {
        errors.add(i + 2);
        continue;
      }
      final item = {
        for (final k in keys)
          if (mapping[k] != null) k: row[mapping[k]!].trim(),
      };
      if (!seen.add(jsonEncode(item.values.take(2).toList()))) {
        duplicates++;
        continue;
      }
      rows.add(item);
    }
    return Preview(rows, errors, duplicates);
  }
}

class Preview {
  final List<Entry> rows;
  final List<int> errors;
  final int duplicates;
  Preview(this.rows, this.errors, this.duplicates);
}
