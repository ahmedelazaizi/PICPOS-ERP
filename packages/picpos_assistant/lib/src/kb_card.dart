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

/// حالة الاعتماد المسجَّلة لبطاقة (م-ح-46): `signed` وقّع المحاسب نصها، و
/// `withheld` قرر ألا تُنشر. بطاقة بلا سجل = غير موقَّعة.
enum KbSignoffStatus { signed, withheld }

final RegExp _sha256Pattern = RegExp(r'^[0-9a-f]{64}$');
final RegExp _datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// سطر في سجل الاعتماد (`packages/picpos_assistant/signoff/signoffs.json`).
/// الاسم الموقِّع جهة لا فرد («المحاسب»). [textSha256] بصمة النص القانونية
/// ([kbTextSha256]) التي وقّعها المحاسب، لا بصمة ملف JSON.
class KbSignoff {
  const KbSignoff({
    required this.status,
    this.textSha256,
    required this.signedBy,
    required this.signedOn,
    required this.docRef,
    this.reason,
  });

  final KbSignoffStatus status;

  /// مطلوبة لـ`signed` فقط (64 خانة سداسية صغيرة).
  final String? textSha256;
  final String signedBy;

  /// `yyyy-mm-dd`.
  final String signedOn;
  final String docRef;

  /// مطلوب لـ`withheld` فقط.
  final String? reason;

  factory KbSignoff.fromJson(Object? json, String cardId) {
    final what = 'signoff of $cardId';
    final m = _asMap(json, what);
    _noUnknownKeys(m, _signoffKeys, what);
    final status = _enum(KbSignoffStatus.values, m['status'], 'status', what);
    final sha = _optString(m, 'text_sha256', what);
    final reason = _optString(m, 'reason', what);
    final on = _string(m, 'signed_on', what);
    if (!_datePattern.hasMatch(on)) {
      throw KbFormatException('$what: signed_on must be yyyy-mm-dd');
    }
    if (status == KbSignoffStatus.signed) {
      if (sha == null || !_sha256Pattern.hasMatch(sha)) {
        throw KbFormatException(
            '$what: a signed card needs a lowercase 64-hex text_sha256');
      }
      if (reason != null) {
        throw KbFormatException('$what: a signed card has no reason');
      }
    } else {
      if (reason == null) {
        throw KbFormatException('$what: a withheld card needs a reason');
      }
      if (sha != null) {
        throw KbFormatException('$what: a withheld card has no text_sha256');
      }
    }
    return KbSignoff(
      status: status,
      textSha256: sha,
      signedBy: _string(m, 'signed_by', what),
      signedOn: on,
      docRef: _string(m, 'doc_ref', what),
      reason: reason,
    );
  }

  /// Fixed key order (feeds the content hash); absent optionals are omitted.
  Map<String, Object?> toJson() => {
        'status': status.name,
        if (textSha256 != null) 'text_sha256': textSha256,
        'signed_by': signedBy,
        'signed_on': signedOn,
        'doc_ref': docRef,
        if (reason != null) 'reason': reason,
      };
}

const Set<String> _signoffKeys = {
  'status', 'text_sha256', 'signed_by', 'signed_on', 'doc_ref', 'reason',
};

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

/// المعاملات التي يجوز لبطاقة أن تقبلها في `action` (مجموعة مغلقة).
const Set<String> kActionAccepts = {
  'period', 'asOf', 'party', 'account', 'product', 'warehouse', 'tab',
};

/// أنواع الفترة الافتراضية المسموحة في `defaultPeriod` (أسماء
/// `AssistantPeriodKind` التي تُحسب من الساعة وحدها).
const Set<String> kActionDefaultPeriods = {
  'today', 'yesterday', 'thisWeek', 'lastWeek', 'thisMonth', 'lastMonth',
  'monthToDate', 'thisYear', 'lastYear',
};

const Set<String> kActionPartyKinds = {'customer', 'supplier'};

final RegExp _screenRefPattern = RegExp(r'^[a-z][A-Za-z0-9]*$');

/// تعريف التوجيه العميق في بطاقة (دراسة التوجيه §3.3): وجهة + ما تقبله من
/// معاملات. اسم `ScreenId` ومعرّف التقرير تفحصهما اختبارات الجذر
/// (`assistant_kb_anchors_test` و`assistant_screenrefs_reachable_test`).
class KbAction {
  const KbAction({
    required this.screenRef,
    required this.label,
    this.reportCategoryId,
    this.reportId,
    this.tab,
    this.requiresPermission,
    this.accepts = const <String>[],
    this.partyKind,
    this.defaultPeriod,
    this.labelWithPeriod,
  });

  final String screenRef;
  final String label;
  final String? reportCategoryId;
  final String? reportId;
  final String? tab;
  final String? requiresPermission;
  final List<String> accepts;
  final String? partyKind;
  final String? defaultPeriod;

  /// تسمية بالفترة، فيها `{period}`.
  final String? labelWithPeriod;

  factory KbAction.fromJson(Object? json, String cardId) {
    final what = 'action of $cardId';
    final m = _asMap(json, what);
    _noUnknownKeys(m, _actionKeys, what);
    final screenRef = _string(m, 'screenRef', what);
    if (!_screenRefPattern.hasMatch(screenRef)) {
      throw KbFormatException('$what: bad screenRef "$screenRef"');
    }
    final accepts = _strings(m['accepts'], 'accepts', what);
    for (final a in accepts) {
      if (!kActionAccepts.contains(a)) {
        throw KbFormatException('$what: accepts "$a" is not in '
            '${(kActionAccepts.toList()..sort()).join('|')}');
      }
    }
    if (accepts.toSet().length != accepts.length) {
      throw KbFormatException('$what: duplicate accepts entry');
    }
    final reportId = _optString(m, 'reportId', what);
    final category = _optString(m, 'reportCategoryId', what);
    if (reportId != null && category == null) {
      throw KbFormatException('$what: reportId needs reportCategoryId');
    }
    final partyKind = _optString(m, 'partyKind', what);
    if (partyKind != null && !kActionPartyKinds.contains(partyKind)) {
      throw KbFormatException('$what: partyKind must be customer or supplier');
    }
    final defaultPeriod = _optString(m, 'defaultPeriod', what);
    if (defaultPeriod != null &&
        !kActionDefaultPeriods.contains(defaultPeriod)) {
      throw KbFormatException('$what: unknown defaultPeriod "$defaultPeriod"');
    }
    final withPeriod = _optString(m, 'labelWithPeriod', what);
    if (withPeriod != null && !withPeriod.contains('{period}')) {
      throw KbFormatException('$what: labelWithPeriod needs {period}');
    }
    return KbAction(
      screenRef: screenRef,
      label: _string(m, 'label', what),
      reportCategoryId: category,
      reportId: reportId,
      tab: _optString(m, 'tab', what),
      requiresPermission: _optString(m, 'requiresPermission', what),
      accepts: accepts,
      partyKind: partyKind,
      defaultPeriod: defaultPeriod,
      labelWithPeriod: withPeriod,
    );
  }

  /// Fixed key order (feeds the content hash); absent optionals are omitted.
  Map<String, Object?> toJson() => {
        'screenRef': screenRef,
        if (reportCategoryId != null) 'reportCategoryId': reportCategoryId,
        if (reportId != null) 'reportId': reportId,
        if (tab != null) 'tab': tab,
        if (requiresPermission != null) 'requiresPermission': requiresPermission,
        'accepts': accepts,
        if (partyKind != null) 'partyKind': partyKind,
        if (defaultPeriod != null) 'defaultPeriod': defaultPeriod,
        'label': label,
        if (labelWithPeriod != null) 'labelWithPeriod': labelWithPeriod,
      };
}

const Set<String> _actionKeys = {
  'screenRef', 'reportCategoryId', 'reportId', 'tab', 'requiresPermission',
  'accepts', 'partyKind', 'defaultPeriod', 'label', 'labelWithPeriod',
};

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
    this.action,
    this.signoff,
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

  /// Optional deep-link definition (kb schema 2). Omitted from [toJson] when
  /// null, so a card without it keeps its serialized form.
  final KbAction? action;

  /// سجل الاعتماد (م-ح-46)، يضعه المولِّد من ملف السجل؛ null = غير موقَّعة.
  /// يُحذف من [toJson] عند null فيبقى شكل البطاقة المسلسل كما كان.
  final KbSignoff? signoff;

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
      action: m['action'] == null ? null : KbAction.fromJson(m['action'], id),
      signoff:
          m['signoff'] == null ? null : KbSignoff.fromJson(m['signoff'], id),
    );
  }

  /// نسخة بسجل الاعتماد [s] (النص كما هو).
  KbCard withSignoff(KbSignoff s) => KbCard(
        id: id,
        kind: kind,
        title: title,
        body: body,
        steps: steps,
        keywords: keywords,
        requiresPermission: requiresPermission,
        screenRef: screenRef,
        anchors: anchors,
        risk: risk,
        phase: phase,
        source: source,
        scenarios: scenarios,
        action: action,
        signoff: s,
      );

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
        if (action != null) 'action': action!.toJson(),
        if (signoff != null) 'signoff': signoff!.toJson(),
      };
}

const Set<String> _cardKeys = {
  'id', 'kind', 'title', 'body', 'steps', 'keywords', 'requiresPermission',
  'screenRef', 'anchors', 'risk', 'phase', 'source', 'scenarios', 'action', 'signoff',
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
