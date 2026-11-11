import 'barcode_normalizer.dart';

/// Normalises free text for forgiving Arabic/Latin matching: lower-cases Latin,
/// drops tashkeel and tatweel, folds alef/hamza variants (أإآٱ→ا, ؤ→و, ئ→ي),
/// ة→ه, ى→ي, Arabic-Indic / Persian digits → ASCII, and collapses whitespace.
String normalizeSearchText(String raw) {
  final out = StringBuffer();
  var lastSpace = true;
  for (final rune in raw.runes) {
    var c = rune;
    if (c >= 0x0660 && c <= 0x0669) {
      c = 0x30 + c - 0x0660;
    } else if (c >= 0x06F0 && c <= 0x06F9) {
      c = 0x30 + c - 0x06F0;
    } else if ((c >= 0x064B && c <= 0x065F) ||
        c == 0x0670 ||
        c == 0x0640 ||
        c == 0x200B ||
        c == 0x200C ||
        c == 0x200D ||
        c == 0x200E ||
        c == 0x200F ||
        c == 0xFEFF) {
      continue;
    } else if (c == 0x0623 || c == 0x0625 || c == 0x0622 || c == 0x0671) {
      c = 0x0627;
    } else if (c == 0x0629) {
      c = 0x0647;
    } else if (c == 0x0649 || c == 0x0626) {
      c = 0x064A;
    } else if (c == 0x0624) {
      c = 0x0648;
    } else if (c == 0x06A9) {
      c = 0x0643; // Persian kaf
    } else if (c == 0x06CC) {
      c = 0x064A; // Persian yeh
    } else if (c >= 0x41 && c <= 0x5A) {
      c += 0x20;
    }
    if (c <= 0x20 || c == 0xA0) {
      if (!lastSpace) out.write(' ');
      lastSpace = true;
    } else {
      out.writeCharCode(c);
      lastSpace = false;
    }
  }
  return out.toString().trimRight();
}

/// How a product matched; lower index = better rank.
enum ProductMatchKind {
  exactBarcode,
  barcodePrefix,
  exactCode,
  namePrefix,
  wordPrefix,
  codePrefix,
  nameSubstring,
  barcodeSubstring,
}

class ProductSearchHit<T> {
  const ProductSearchHit(this.product, this.kind);
  final T product;
  final ProductMatchKind kind;
}

class _Entry<T> {
  _Entry(this.product, this.index, this.name, this.words, this.code,
      this.barcodes)
      : hay = '$name\u0001$code\u0001${barcodes.join('\u0001')}';
  final T product;
  final int index;
  final String name;
  final List<String> words;
  final String code;
  final List<String> barcodes;

  /// Everything searchable in one string: a cheap first-pass substring gate.
  final String hay;
}

/// In-memory predictive product search shared by the phone apps. Build once
/// per catalog snapshot (O(n)); each query is a linear scan over precomputed
/// normalised strings, so 7000 products stay well under a few ms per query.
///
/// A query is split on spaces; EVERY word must match the product (AND) via
/// name substring, product code or barcode. The product's rank is its worst
/// word rank, improved to a name-prefix rank when the whole query prefixes the
/// name. Ties keep shorter names first, then catalog order.
class ProductSearchIndex<T> {
  ProductSearchIndex(
    Iterable<T> products, {
    required String Function(T) name,
    String Function(T)? code,
    Iterable<String> Function(T)? barcodes,
    this.minQueryLength = 2,
  }) {
    var i = 0;
    for (final p in products) {
      final n = normalizeSearchText(name(p));
      _entries.add(
        _Entry<T>(
          p,
          i++,
          n,
          n.isEmpty ? const [] : n.split(' '),
          code == null ? '' : normalizeSearchText(code(p)),
          [
            if (barcodes != null)
              for (final b in barcodes(p))
                if (normalizeScannedBarcode(b).isNotEmpty)
                  normalizeScannedBarcode(b).toLowerCase(),
          ],
        ),
      );
    }
    for (final e in _entries) {
      final h = e.hay;
      for (var k = 0; k + 3 <= h.length; k++) {
        final key = (h.codeUnitAt(k) << 32) |
            (h.codeUnitAt(k + 1) << 16) |
            h.codeUnitAt(k + 2);
        final list = _trigrams.putIfAbsent(key, () => <int>[]);
        if (list.isEmpty || list.last != e.index) list.add(e.index);
      }
    }
    _names = _Sweep([for (final e in _entries) e.name]);
    _ids = _Sweep([for (final e in _entries) '${e.code}\u0001${e.barcodes.join('\u0001')}']);
  }

  final int minQueryLength;
  final _entries = <_Entry<T>>[];

  /// One big string per field family: a single `indexOf` sweep finds the
  /// candidates far faster than a `contains` call per product. Arabic words
  /// never need the code/barcode sweep.
  late final _Sweep _names, _ids;

  /// Trigram (3 UTF-16 units) -> ascending entry indexes: makes any word of
  /// 3+ characters a near-instant lookup of its rarest trigram's postings.
  final _trigrams = <int, List<int>>{};

  int get length => _entries.length;

  /// Best matches first, at most [limit]. Empty for a query shorter than
  /// [minQueryLength] normalised characters.
  List<T> search(String query, {int limit = 8}) =>
      searchHits(query, limit: limit).map((h) => h.product).toList();

  List<ProductSearchHit<T>> searchHits(String query, {int limit = 8}) {
    final q = normalizeSearchText(query);
    if (q.runes.length < minQueryLength || limit <= 0) return const [];
    final tokens = q.split(' ');
    final tokenBarcodes = [
      for (final t in tokens) normalizeScannedBarcode(t).toLowerCase(),
    ];
    final barcodeQuery = normalizeScannedBarcode(query).toLowerCase();
    // Top-`limit` selection by insertion: no full sort of thousands of hits.
    final best = <_Scored<T>>[];
    for (final e in _candidates(tokens, tokenBarcodes, barcodeQuery)) {
      final kind = _rank(e, q, tokens, tokenBarcodes, barcodeQuery);
      if (kind == null) continue;
      final s = _Scored<T>(e, kind);
      if (best.length == limit && !s.beats(best.last)) continue;
      var at = best.length;
      while (at > 0 && s.beats(best[at - 1])) {
        at--;
      }
      best.insert(at, s);
      if (best.length > limit) best.removeLast();
    }
    return [for (final s in best) ProductSearchHit(s.e.product, s.kind)];
  }

  /// Entries whose haystack contains the longest word, in catalog order. Every candidate is verified by [_rank].
  Iterable<_Entry<T>> _candidates(
    List<String> tokens,
    List<String> tokenBarcodes,
    String barcodeQuery,
  ) {
    var driver = 0;
    for (var i = 1; i < tokens.length; i++) {
      if (tokens[i].length > tokens[driver].length) driver = i;
    }
    final found = <int>{};
    final needles = <String>{
      tokens[driver],
      if (tokenBarcodes[driver].isNotEmpty) tokenBarcodes[driver],
    };
    for (final needle in needles) {
      if (needle.length >= 3) {
        found.addAll(_rarestPostings(needle));
        continue;
      }
      found.addAll(_names.find(needle));
      if (_asciiAlnum.hasMatch(needle)) found.addAll(_ids.find(needle));
    }
    final sorted = found.toList()..sort();
    return [for (final i in sorted) _entries[i]];
  }
  /// The shortest posting list among the needle's trigrams (a superset of the
  /// entries containing the needle; [_rank] verifies each).
  List<int> _rarestPostings(String needle) {
    List<int>? best;
    for (var k = 0; k + 3 <= needle.length; k++) {
      final key = (needle.codeUnitAt(k) << 32) |
          (needle.codeUnitAt(k + 1) << 16) |
          needle.codeUnitAt(k + 2);
      final list = _trigrams[key];
      if (list == null) return const [];
      if (best == null || list.length < best.length) best = list;
    }
    return best ?? const [];
  }

  ProductMatchKind? _rank(
    _Entry<T> e,
    String q,
    List<String> tokens,
    List<String> tokenBarcodes,
    String barcodeQuery,
  ) {
    final hay = e.hay;
    var allTokens = true;
    for (var i = 0; i < tokens.length; i++) {
      final tb = tokenBarcodes[i];
      if (!hay.contains(tokens[i]) &&
          (tb.isEmpty || tb == tokens[i] || !hay.contains(tb))) {
        allTokens = false;
        break;
      }
    }
    if (!allTokens) return null;
    if (barcodeQuery.isNotEmpty && e.barcodes.isNotEmpty) {
      var prefix = false;
      for (final b in e.barcodes) {
        if (b == barcodeQuery) return ProductMatchKind.exactBarcode;
        if (b.startsWith(barcodeQuery)) prefix = true;
      }
      if (prefix) return ProductMatchKind.barcodePrefix;
    }
    if (e.code.isNotEmpty && e.code == q) return ProductMatchKind.exactCode;
    var worst = -1;
    for (var i = 0; i < tokens.length; i++) {
      final k = _tokenRank(e, tokens[i], tokenBarcodes[i]);
      if (k < 0) return null; // AND: every word must match
      if (k > worst) worst = k;
    }
    if (e.name.startsWith(q)) return ProductMatchKind.namePrefix;
    return ProductMatchKind.values[worst];
  }

  /// Rank index of the token's best match in [e], or -1.
  int _tokenRank(_Entry<T> e, String t, String tb) {
    if (e.name.startsWith(t)) return ProductMatchKind.namePrefix.index;
    for (final w in e.words) {
      if (w.startsWith(t)) return ProductMatchKind.wordPrefix.index;
    }
    if (e.code.isNotEmpty && e.code.startsWith(t)) {
      return ProductMatchKind.codePrefix.index;
    }
    if (e.name.contains(t)) return ProductMatchKind.nameSubstring.index;
    if (tb.isNotEmpty && e.barcodes.isNotEmpty) {
      for (final b in e.barcodes) {
        if (b.startsWith(tb)) return ProductMatchKind.codePrefix.index;
      }
      // Longer digit strings may be the tail of a barcode (partial read).
      if (tb.length >= 4) {
        for (final b in e.barcodes) {
          if (b.contains(tb)) return ProductMatchKind.barcodeSubstring.index;
        }
      }
    }
    return -1;
  }
}

class _Scored<T> {
  _Scored(this.e, this.kind);
  final _Entry<T> e;
  final ProductMatchKind kind;

  bool beats(_Scored<T> o) {
    if (kind != o.kind) return kind.index < o.kind.index;
    if (e.name.length != o.e.name.length) return e.name.length < o.e.name.length;
    return e.index < o.e.index;
  }
}
final _asciiAlnum = RegExp('[a-z0-9]');

class _Sweep {
  _Sweep(List<String> parts) {
    final joined = StringBuffer();
    var offset = 0;
    for (final part in parts) {
      starts.add(offset);
      joined.write(part);
      joined.write('\u0002');
      offset += part.length + 1;
    }
    text = joined.toString();
  }

  final starts = <int>[];
  late final String text;

  /// Indexes of the entries whose part contains [needle] (each once).
  Iterable<int> find(String needle) {
    final out = <int>[];
    var from = 0;
    while (true) {
      final at = text.indexOf(needle, from);
      if (at < 0) break;
      final idx = _entryAt(at);
      out.add(idx);
      from = idx + 1 < starts.length ? starts[idx + 1] : text.length;
    }
    return out;
  }

  int _entryAt(int offset) {
    var lo = 0, hi = starts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (starts[mid] <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }
}