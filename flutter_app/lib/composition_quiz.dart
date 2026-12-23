import 'dart:math';

/// Accept a list only when each part is identifiable. Never grade a partial list.
Set<String>? ingredientNames(String text) {
  final parts = text
      .trim()
      .replaceAll(RegExp(r'[ \t]'), '')
      .replaceFirst(RegExp(r'^(药物)?组成[：:]'), '')
      .replaceAll(RegExp(r'（(?:为末|生者[^）]+|鲜者[^）]+)）'), '')
      .split(RegExp(r'[、，,＼。\n；;]'));
  final names = <String>{};
  final token = RegExp(
    r'^([\u4e00-\u9fff]{2,6}?)(?:（炙）)?(?:各?\]?[Sl]?\d+(?:g?[～~—一-]\d+)?(?:g|克|枚|ml|毫升|片|[Ss])?|适量|[一二三四五六七八九十]+片)?$',
  );
  for (final part in parts) {
    if (part.isEmpty) continue;
    if (RegExp(
      r'^(?:水煎|先煎|先煮|用开水|用水|水煮|水蜜调匀|水酒合煎|将|上药|上[一二三四五六七八九十余\d]+味|用法|服法|煎服|散法|丸剂|制丸法|以水|每服|共研|通常|四味药|三味药|阿胶烊化|米醋与水|（黄酒)',
    ).hasMatch(part)) {
      break;
    }
    final name = token.firstMatch(part)?.group(1);
    if (name == null ||
        const {'甘苹', '爽甘草', '廑虫', '于姜'}.contains(name) ||
        RegExp(r'煎|服|取汁|分次|研末|捣碎|适量|^各|^或').hasMatch(name)) {
      return null;
    }
    names.add(part.contains('（炙）') ? '$name（炙）' : name);
  }
  return names.isEmpty || names.length > 20 ? null : names;
}

class CompositionQuiz {
  CompositionQuiz._(this.answers, this.options, this.fullText);
  final Set<String> answers;
  final List<String> options;
  final bool fullText;
  final selected = <String>{};

  static CompositionQuiz? make(
    String text,
    List<String> others, {
    Random? random,
  }) {
    final names = ingredientNames(text);
    final candidates =
        others
            .where((s) => s.trim().isNotEmpty && s.trim() != text.trim())
            .toSet()
            .toList()
          ..shuffle(random);
    if (names != null) {
      final pool = <String>{};
      for (final other in candidates) {
        final choices = ingredientNames(other);
        if (choices == null) continue;
        for (final name in choices) {
          if (!text.contains(name) &&
              !names.any((a) => a.contains(name) || name.contains(a))) {
            pool.add(name);
          }
        }
      }
      if (pool.isNotEmpty) {
        final extra = pool.toList()..shuffle(random);
        return CompositionQuiz._(
          names,
          [...names, ...extra.take(4)]..shuffle(random),
          false,
        );
      }
    }
    if (candidates.isEmpty) return null;
    return CompositionQuiz._(
      {text},
      [text, ...candidates.take(2)]..shuffle(random),
      true,
    );
  }

  void toggle(String value) {
    if (fullText) selected.clear();
    if (!selected.add(value)) selected.remove(value);
  }

  String get feedback {
    if (fullText) {
      return selected.contains(answers.single) ? '回答正确' : '回答有误，请核对原文';
    }
    final right = answers.intersection(selected);
    final missed = answers.difference(selected);
    final wrong = selected.difference(answers);
    return [
      if (missed.isEmpty && wrong.isEmpty) '全部答对了',
      '选对 ${right.length}/${answers.length} 味',
      if (right.isNotEmpty) '选对　${right.join("、")}',
      if (missed.isNotEmpty) '漏选　${missed.join("、")}',
      if (wrong.isNotEmpty) '多选　${wrong.join("、")}',
    ].join('\n');
  }
}
