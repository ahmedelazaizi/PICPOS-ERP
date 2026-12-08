/// The knowledge-base card model (batch D-1). Pure data: no retrieval, no
/// search, no dialects (those arrive in batch D-3), and no company data ever.
library;

/// Thrown for any malformed card or knowledge-base document.
class KbFormatException implements Exception {
  KbFormatException(this.message);
  final String message;
  @override
  String toString() => 'KbFormatException: $message';
}

enum KbKind {
  screen,
  permission,
  message,
  purpose,
  status,
  procedure,
  concept,
  limit,
}

/// Damage of a wrong answer; `high` adds a fixed warning line later (rule 8).
enum KbRisk { low, medium, high }

/// `generated` cards come from tool/gen_assistant_kb.dart; `manual` cards are
/// hand-written under packages/picpos_assistant/cards and pinned by anchors.
enum KbSource { generated, manual }

final RegExp _idPattern = RegExp(r'^[a-z][A-Za-z0-9_.]*$');
final RegExp _scenarioPattern = RegExp(r'^S\d{2}$');

/// A pointer from a card into the code. Exactly one of [symbol] (an
/// identifier that must appear in [file]) or [value] (a literal text that
/// must appear in [file]) is set. Checked mechanically by the root test
/// `assistant_kb_anchors_test.dart`, so knowledge cannot go stale silently.
class KbAnchor {
  const KbAnchor({required this.file, this.symbol, this.value});

  /// Repository-relative path with forward slashes.
  final String file;
  final String? symbol;
  final String? value;

  factory KbAnchor.fromJson(Object? json) {
    final m = _asMap(json, 'anchor');
    _noUnknownKeys(m, const {'file', 'symbol', 'value'}, 'anchor');
    final file = _string(m, 'file', 'anchor');
    final symbol = m['symbol'];
    final value = m['value'];
    if (symbol != null && symbol is! String ||
        value != null && value is! String) {
      throw KbFormatException('anchor symbol/value must be strings');
    }
    final hasSymbol = symbol is String && symbol.isNotEmpty;
    final hasValue = value is String && value.isNotEmpty;
    if (hasSymbol == hasValue) {
      throw KbFormatException(
          'anchor in $file needs exactly one of symbol or value');
    }
    return KbAnchor(
      file: file,
      symbol: hasSymbol ? symbol : null,
      value: hasValue ? value : null,
    );
  }

  Map<String, Object?> toJson() => {
        'file': file,
        if (symbol != null) 'symbol': symbol,
        if (value != null) 'value': value,
      };
}

class KbCard {
  const KbCard({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    this.steps = const [],
    required this.keywords,
    required this.requiresPermission,
    required this.screenRef,
    required this.anchors,
    required this.risk,
    required this.phase,
    required this.source,
    required this.scenarios,
  });

  /// Stable, never changes once published (`screen.pos`, `perm.pos_access`).
  final String id;
  final KbKind kind;

  /// Plain Arabic (MSA); UI labels appear verbatim between « ».
  final String title;
  final String body;
  final List<String> steps;
  final List<String> keywords;

  /// Legacy permission code of the central registry, or null.
  final String? requiresPermission;

  /// Screen id of the screen catalog (`pos`, `fiscalYear`), or null.
  final String? screenRef;
  final List<KbAnchor> anchors;
  final KbRisk risk;

  /// 1 guidance, 2 reads data, 3 executes.
  final int phase;
  final KbSource source;

  /// Scenario ids (`S01`..) of the design catalog this card serves.
  final List<String> scenarios;

  factory KbCard.fromJson(Object? json) {
    final m = _asMap(json, 'card');
    _noUnknownKeys(m, _cardKeys, 'card');
    final id = _string(m, 'id', 'card');
    if (!_idPattern.hasMatch(id)) {
      throw KbFormatException('card id "$id" must match ${_idPattern.pattern}');
    }
    final title = _string(m, 'title', id);
    final body = _string(m, 'body', id);
    final anchorsJson = m['anchors'];
    if (anchorsJson is! List || anchorsJson.isEmpty) {
      throw KbFormatException('card $id needs at least one anchor');
    }
    final phase = m['phase'];
    if (phase is! int || phase < 1 || phase > 3) {
      throw KbFormatException('card $id phase must be 1, 2 or 3');
    }
    final scenarios = _strings(m['scenarios'], 'scenarios', id);
    for (final s in scenarios) {
      if (!_scenarioPattern.hasMatch(s)) {
        throw KbFormatException('card $id has a bad scenario id "$s"');
      }
    }
    return KbCard(
      id: id,
      kind: _enum(KbKind.values, m['kind'], 'kind', id),
      title: title,
      body: body,
      steps: _strings(m['steps'], 'steps', id),
      keywords: _strings(m['keywords'], 'keywords', id),
      requiresPermission: _optString(m, 'requiresPermission', id),
      screenRef: _optString(m, 'screenRef', id),
      anchors: [for (final a in anchorsJson) KbAnchor.fromJson(a)],
      risk: _enum(KbRisk.values, m['risk'] ?? 'low', 'risk', id),
      phase: phase,
      source: _enum(KbSource.values, m['source'] ?? 'manual', 'source', id),
      scenarios: scenarios,
    );
  }

  /// Fixed key order: the serialized form feeds the content hash.
  Map<String, Object?> toJson() => {
        'id': id,
        'kind': kind.name,
        'title': title,
        'body': body,
        'steps': steps,
        'keywords': keywords,
        'requiresPermission': requiresPermission,
        'screenRef': screenRef,
        'anchors': [for (final a in anchors) a.toJson()],
        'risk': risk.name,
        'phase': phase,
        'source': source.name,
        'scenarios': scenarios,
      };
}

const Set<String> _cardKeys = {
  'id', 'kind', 'title', 'body', 'steps', 'keywords', 'requiresPermission',
  'screenRef', 'anchors', 'risk', 'phase', 'source', 'scenarios',
};

Map<String, Object?> _asMap(Object? json, String what) {
  if (json is! Map) throw KbFormatException('$what must be a JSON object');
  return json.cast<String, Object?>();
}

void _noUnknownKeys(Map<String, Object?> m, Set<String> known, String what) {
  for (final k in m.keys) {
    if (!known.contains(k)) {
      throw KbFormatException('$what has an unknown field "$k"');
    }
  }
}

String _string(Map<String, Object?> m, String key, String what) {
  final v = m[key];
  if (v is! String || v.trim().isEmpty) {
    throw KbFormatException('$what: field "$key" is missing or empty');
  }
  return v;
}

String? _optString(Map<String, Object?> m, String key, String what) {
  final v = m[key];
  if (v == null) return null;
  if (v is! String || v.trim().isEmpty) {
    throw KbFormatException('$what: field "$key" must be null or non-empty');
  }
  return v;
}

List<String> _strings(Object? v, String key, String what) {
  if (v == null) return const [];
  if (v is! List) throw KbFormatException('$what: "$key" must be a list');
  return [
    for (final e in v)
      if (e is String && e.trim().isNotEmpty)
        e
      else
        throw KbFormatException('$what: "$key" must hold non-empty strings'),
  ];
}

T _enum<T extends Enum>(List<T> values, Object? v, String key, String what) {
  for (final e in values) {
    if (e.name == v) return e;
  }
  throw KbFormatException('$what: unknown $key "$v"');
}
