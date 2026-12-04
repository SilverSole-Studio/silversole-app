import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// 問銀足's fixed Q&A bank: written answers with their sources, found by a
/// category or a word. Nothing here calls a model or the network; the bank is
/// one bundled JSON file ([qaBankAsset]) that can be swapped for a reviewed one.
const qaBankAsset = 'assets/ask/qa_bank.json';

class QaCategory {
  const QaCategory({required this.id, required this.name});

  final String id;
  final String name;
}

class QaItem {
  const QaItem({
    required this.code,
    required this.category,
    required this.question,
    required this.answer,
    this.aliases = const [],
    this.keywords = '',
    this.tag = '',
    this.source = '',
    this.url = '',
  });

  factory QaItem.fromJson(Map<String, dynamic> j) => QaItem(
    code: j['code'] as String,
    category: (j['category'] as String?) ?? '',
    question: j['question'] as String,
    answer: j['answer'] as String,
    aliases: [for (final a in (j['aliases'] as List? ?? const [])) a as String],
    keywords: (j['keywords'] as String?) ?? '',
    tag: (j['tag'] as String?) ?? '',
    source: (j['source'] as String?) ?? '',
    url: (j['url'] as String?) ?? '',
  );

  final String code;
  final String category;
  final String question;
  final String answer;
  final List<String> aliases;

  /// Space separated words.
  final String keywords;

  /// Short label for the kind of source, e.g. 國際指引, 研究.
  final String tag;
  final String source;

  /// Empty when the source has no page to open.
  final String url;
}

/// The result of one search box entry.
class QaSearchResult {
  const QaSearchResult({required this.items, required this.medical});

  final List<QaItem> items;

  /// The words touched a medical keyword: show the fixed hand-over card.
  final bool medical;
}

class QaBank {
  const QaBank({
    required this.version,
    required this.categories,
    required this.medicalKeywords,
    required this.medicalReply,
    required this.items,
  });

  factory QaBank.fromJson(Map<String, dynamic> j) => QaBank(
    version: (j['version'] as String?) ?? '',
    categories: [
      for (final c in (j['categories'] as List? ?? const []))
        QaCategory(
          id: (c as Map)['id'] as String,
          name: c['name'] as String,
        ),
    ],
    medicalKeywords: [
      for (final k in (j['medical_keywords'] as List? ?? const [])) k as String,
    ],
    medicalReply: (j['medical_reply'] as String?) ?? '',
    items: [
      for (final i in (j['items'] as List? ?? const []))
        QaItem.fromJson(i as Map<String, dynamic>),
    ],
  );

  factory QaBank.fromJsonString(String s) =>
      QaBank.fromJson(jsonDecode(s) as Map<String, dynamic>);

  static Future<QaBank> load() async =>
      QaBank.fromJsonString(await rootBundle.loadString(qaBankAsset));

  final String version;
  final List<QaCategory> categories;
  final List<String> medicalKeywords;
  final String medicalReply;
  final List<QaItem> items;

  static String _norm(String s) => s.trim().toLowerCase();

  /// True when [query] contains any medical keyword.
  bool isMedical(String query) {
    final q = _norm(query);
    if (q.isEmpty) return false;
    return medicalKeywords.any((k) => k.isNotEmpty && q.contains(_norm(k)));
  }

  /// Items in [category] (null or empty = all).
  List<QaItem> inCategory(String? category) => [
    for (final i in items)
      if (category == null || category.isEmpty || i.category == category) i,
  ];

  /// Score of [item] for [query]; 0 = no match. A substring of the question or
  /// an alias counts most, then a keyword found in the query (or the other way
  /// round), then the answer text.
  static int score(QaItem item, String query) {
    final q = _norm(query);
    if (q.isEmpty) return 0;
    var s = 0;
    if (_norm(item.question).contains(q)) s += 10;
    for (final a in item.aliases) {
      final n = _norm(a);
      if (n.isNotEmpty && (n.contains(q) || q.contains(n))) s += 8;
    }
    for (final k in item.keywords.split(RegExp(r'\s+'))) {
      final n = _norm(k);
      if (n.isEmpty) continue;
      if ((n.length >= 2 && q.contains(n)) || (q.length >= 2 && n.contains(q))) {
        s += 4;
      }
    }
    if (_norm(item.answer).contains(q)) s += 1;
    return s;
  }

  /// Filters by [query] (empty = everything) inside [category], best match
  /// first, and flags medical wording. Medical wording is checked on the whole
  /// query whatever the category.
  QaSearchResult search(String query, {String? category}) {
    final pool = inCategory(category);
    final q = query.trim();
    if (q.isEmpty) return QaSearchResult(items: pool, medical: false);
    final scored = <(int, int, QaItem)>[];
    for (var i = 0; i < pool.length; i++) {
      final s = score(pool[i], q);
      if (s > 0) scored.add((s, i, pool[i]));
    }
    scored.sort((a, b) => b.$1 != a.$1 ? b.$1.compareTo(a.$1) : a.$2.compareTo(b.$2));
    return QaSearchResult(
      items: [for (final e in scored) e.$3],
      medical: isMedical(q),
    );
  }
}
