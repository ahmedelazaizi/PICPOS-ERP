/// التوجيه العميق وتصحيح لوحة المفاتيح فوق [LocalRetrievalEngine.answerPlain]
/// (دراسة التوجيه §3.4–§3.5). منفصل عن المحرك كي لا يكبر ملفه.
///
/// المبدأ: لا تغيير حيث لا إجراء. يُرتَّب السؤال بعد حذف مقاطع الفترة والطرف
/// ([extract])؛ فإن لم تكن البطاقة الفائزة تحمل `action` (أو لم يكن قرارها جواباً
/// مباشراً) عاد الجواب القديم بلا أي تغيير. ولا يحمل `action` أبداً: «ربما
/// تقصد»، «لا أعرف»، ولا حجب الصلاحية، ولا طلبات التنفيذ و«من عدّل».
library;

import 'answer_decision.dart';
import 'arabic_text.dart';
import 'dialect_lexicon.dart' show QuestionForm, kDataNouns;
import 'engine_api.dart';
import 'keyboard_layout.dart';
import 'kb_card.dart';
import 'local_retrieval_engine.dart';
import 'query_guards.dart';
import 'query_params.dart';

/// مقدمة الجواب حين فُسِّر السؤال على أنه كتابة بلوحة مفاتيح إنجليزية.
const String kKeyboardNote = 'فُسِّر سؤالك على أنه كتابة بلوحة مفاتيح إنجليزية، '
    'أي: ';

/// نص رفض السرّ الثابت: لا يُعاد تفسيره بلوحة أخرى.
const String _refusalText = kSensitiveRefusalText;

final Set<String> _dataStems = {
  for (final w in normalizedSet(kDataNouns)) stemToken(w),
};

/// الجواب الكامل: استخراج المعاملات والإجراء، ثم تصحيح اللوحة إن بقي «لا أعرف».
AssistantAnswer answerWithDeepLink(
    LocalRetrievalEngine e, String question, AssistantContext ctx) {
  final first = _routed(e, question, ctx);
  if (first.withheldCardId != null) return first;
  if (!first.isUnknown || first.text == _refusalText) return first;
  final fixed = fixKeyboardLayout(question, e.isKnownWord);
  if (fixed == null) return first;
  final second = _routed(e, fixed, ctx);
  if (second.isUnknown) return first;
  if (second.withheldCardId != null) return second;
  return second.copyWith(
    text: '$kKeyboardNote«$fixed»\n${second.text}',
    interpretedAs: fixed,
  );
}

AssistantAnswer _routed(
    LocalRetrievalEngine e, String question, AssistantContext ctx) {
  final plain = e.answerPlain(question, ctx);
  // سؤال طابق بطاقة محجوبة: نص الحياد وحده، بلا إجراء ولا توجيه عميق.
  if (plain.withheldCardId != null) return plain;
  final now = ctx.now ?? DateTime.now();
  final ex = extract(question, now);
  final residual = ex.isEmpty ? question : ex.residualQuestion;

  final raw = e.rank(residual, ctx);
  // اسمُ حسابٍ في السؤال ⇒ بطاقةُ الحساب تتقدّم ولو تعادلت معها بطاقاتُ الكشف
  // (وقد تقع خارج نافذة التثبيت).
  final acct = ctx.pinnedCardId == null ? _accountCard(raw, ex) : null;
  final pin = ctx.pinnedCardId ?? acct?.card.id;
  final ranked = acct == null
      ? pinFirst(raw, pin)
      : [acct, ...raw.where((r) => !identical(r, acct))];
  if (ranked.isEmpty || decideTier(ranked, pinnedId: pin) != AnswerTier.direct) {
    return plain;
  }
  final y = _pickActionable(ranked, ex);
  final ka = y?.card.action;
  if (y == null || ka == null) return plain;

  // طلب أرقام: يبقى «خارج النطاق» بنصه، ويُضاف زر الشاشة التي ترى الأرقام.
  if (plain.outOfScope) {
    if (!_isNumbersRequest(e.analyze(question))) return plain;
    return _guard(ka, ctx) == null
        ? plain
        : plain.copyWith(
            action: _build(ka, ex, now, y.confidence >= kConfidenceThreshold));
  }

  // لا يُنقض جوابٌ مباشر لبطاقة أخرى إلا إن كانت الفائزة بعد الحذف ضمن أول
  // ثلاث بطاقات للسؤال كما كُتب (فالسؤال يخصها فعلاً لا اسم عابر).
  final answered = !plain.isUnknown && !plain.tentative;
  if (answered &&
      (plain.citations.isEmpty || plain.citations.first.cardId != y.card.id) &&
      !e.rank(question, ctx).take(3).any((r) => r.card.id == y.card.id)) {
    return plain;
  }

  // مسار الحساب: البطاقةُ قد تقع خارج نافذة التثبيت في ترتيب المتبقّي، فيُسأل
  // المحرّكُ بعنوانها نفسه (يُرجّحها أولاً) ويبقى الجوابُ جوابَها.
  final base = acct != null
      ? e.answerPlain(y.card.title, _pinned(ctx, y.card.id))
      : (ex.isEmpty ? plain : e.answerPlain(residual, _pinned(ctx, y.card.id)));
  if (base.missingPermission != null) return base;
  if (base.isUnknown ||
      base.tentative ||
      base.outOfScope ||
      base.citations.isEmpty ||
      base.citations.first.cardId != y.card.id) {
    return plain;
  }
  final need = ka.requiresPermission;
  if (need != null && !ctx.userPermissions.contains(need)) {
    return e.permissionAnswer(need, base.confidence);
  }
  if (_guard(ka, ctx) == null) return base;
  return base.copyWith(
      action: _build(ka, ex, now, base.confidence >= kConfidenceThreshold));
}

AssistantContext _pinned(AssistantContext c, String cardId) => AssistantContext(
      currentScreenId: c.currentScreenId,
      userPermissions: c.userPermissions,
      dialect: c.dialect,
      mode: c.mode,
      pinnedCardId: cardId,
      now: c.now,
      availableScreenRefs: c.availableScreenRefs,
    );

/// «كشف حساب البنك الأهلي»: اسمٌ يبدو حسابَ دليل لا طرفاً ⇒ بطاقة تقبل
/// الحساب (دفتر الأستاذ) تتقدّم على كشف العميل/المورد، فتبقى «كشف حساب
/// أحمد» (اسم غير معروف الصنف) على كشف الطرف كما كانت.
RankedCard? _accountCard(List<RankedCard> ranked, ExtractedParams ex) {
  final acc = ex.account;
  if (ranked.isEmpty || acc == null || ex.party != null) return null;
  if (!looksLikeAccountName(acc.normalized)) return null;
  for (final r in ranked.take(4)) {
    if (r.rankScore < kSecondCardRatio * ranked.first.rankScore) break;
    final a = r.card.action;
    if (r.anchored && a != null && a.accepts.contains('account')) return r;
  }
  return null;
}

/// البطاقة صاحبة الإجراء: الأولى إن كان لها `action`؛ وإن استُخرجت معاملات
/// فأول بطاقة قريبة منها (نسبة [kSecondCardRatio]) مُرسّاة وتقبل أحدها.
RankedCard? _pickActionable(List<RankedCard> ranked, ExtractedParams ex) {
  final top = ranked.first;
  if (!ex.isEmpty) {
    for (final r in ranked.take(3)) {
      if (r.rankScore < kSecondCardRatio * top.rankScore) break;
      final a = r.card.action;
      if (r.anchored && a != null && _acceptsAny(a, ex)) return r;
    }
  }
  return top.card.action == null ? null : top;
}

bool _acceptsAny(KbAction a, ExtractedParams ex) =>
    ex.period != null && (a.accepts.contains('period') || a.accepts.contains('asOf')) ||
    (ex.party != null || ex.account != null) &&
        (a.accepts.contains('party') || a.accepts.contains('account')) ||
    ex.product != null && a.accepts.contains('product');
/// الإجراء إن سمحت به الصلاحية وقائمة الشاشات المتاحة، وإلا null.
KbAction? _guard(KbAction ka, AssistantContext ctx) {
  final need = ka.requiresPermission;
  if (need != null && !ctx.userPermissions.contains(need)) return null;
  final avail = ctx.availableScreenRefs;
  if (avail != null && !avail.contains(ka.screenRef)) return null;
  return ka;
}

/// «كم مبيعات اليوم؟»/«اعرض لي رصيد العميل»: طلب أرقام (لا تنفيذ ولا «من عدّل»).
bool _isNumbersRequest(QueryAnalysis q) {
  bool anyData() => q.tokens.any(
      (t) => _dataStems.contains(t) || _dataStems.contains(stemToken(t)));
  if (q.forms.contains(QuestionForm.quantity) && anyData()) return true;
  return isShowDataRequest(q.tokens, hasQuestionForm: q.forms.isNotEmpty);
}

AssistantPeriodKind? _kindNamed(String name) {
  for (final k in AssistantPeriodKind.values) {
    if (k.name == name) return k;
  }
  return null;
}

/// «حتى X» من أي فترة: تاريخ نهايتها.
AssistantPeriod _asOf(AssistantPeriod p) => AssistantPeriod(
      kind: AssistantPeriodKind.asOf,
      from: DateTime(p.to.year, p.to.month, 1),
      to: p.to,
      label: 'حتى ${p.to.day}/${p.to.month}/${p.to.year}',
      sourceText: p.sourceText,
    );

/// يركّب الإجراء من تعريف البطاقة والمعاملات المستخرجة. [withParams] = false
/// (ثقة دون العتبة) ⇒ يُفتح الهدف بلا تعبئة (الفشل آمن).
AssistantAction _build(
    KbAction ka, ExtractedParams ex, DateTime now, bool withParams) {
  final ignored = <String>[];
  final takesPeriod = ka.accepts.contains('period');
  final takesAsOf = ka.accepts.contains('asOf');
  final takesParty = ka.accepts.contains('party');
  final takesAccount = ka.accepts.contains('account');
  final takesProduct = ka.accepts.contains('product');

  AssistantPeriod? period;
  AssistantTextParam? party, account, product;
  String? partyKind;

  if (withParams) {
    final p = ex.period;
    if (p != null) {
      if (takesPeriod) {
        period = p.kind == AssistantPeriodKind.asOf
            ? p.copyWith(kind: AssistantPeriodKind.custom)
            : p;
      } else if (takesAsOf) {
        period = p.kind == AssistantPeriodKind.asOf ? p : _asOf(p);
      } else {
        ignored.add('period');
      }
    }
    final pk = ex.partyKind;
    if (ex.party != null) {
      if (takesParty && (ka.partyKind == null || pk == null || ka.partyKind == pk)) {
        party = ex.party;
        partyKind = ka.partyKind ?? pk;
      } else {
        ignored.add('party');
      }
    } else if (takesParty && !takesAccount && ex.account != null) {
      // «كشف حساب أحمد»: الاسم بعد «حساب» اسم الطرف لهدف يقبل الطرف لا الحساب.
      party = ex.account;
      partyKind = ka.partyKind;
    }
    if (ex.account != null) {
      if (takesAccount) {
        account = ex.account;
      } else if (!identical(party, ex.account)) {
        ignored.add('account');
      }
    }
    if (ex.product != null) {
      if (takesProduct) {
        product = ex.product;
      } else {
        ignored.add('product');
      }
    }
  }
  partyKind ??= ka.partyKind;

  final dp = ka.defaultPeriod;
  if (period == null && takesPeriod && dp != null) {
    final k = _kindNamed(dp);
    period = k == null ? null : simplePeriod(k, now);
  }

  final withPeriod = ka.labelWithPeriod;
  final label = period != null && withPeriod != null
      ? withPeriod.replaceAll('{period}', period.label)
      : ka.label;
  return AssistantAction(
    screenRef: ka.screenRef,
    label: label,
    reportCategoryId: ka.reportCategoryId,
    reportId: ka.reportId,
    tab: ka.tab,
    requiresPermission: ka.requiresPermission,
    period: period,
    party: party,
    partyKind: partyKind,
    account: account,
    product: product,
    ignored: ignored,
  );
}
