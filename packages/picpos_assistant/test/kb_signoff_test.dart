// آلية الاعتماد والحجب (م-ح-46): بصمة النص القانونية، حجب البطاقة withheld في
// كل مسار، سياسة البطاقة عالية المخاطرة غير الموقَّعة، وصحة التوقيع بالبصمة.
import 'dart:convert';
import 'dart:io';

import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:test/test.dart';

const String _withheldId = 'proc.sync_all';
const String _highId = 'proc.close_month';
const String _signedId = 'proc.sealed';

Map<String, Object?> _card(
  String id,
  String kind,
  String title,
  String body, {
  List<String> steps = const [],
  List<String> keywords = const [],
  String? screen,
  String risk = 'low',
  Map<String, Object?>? action,
  Map<String, Object?>? signoff,
}) =>
    {
      'id': id,
      'kind': kind,
      'title': title,
      'body': body,
      'steps': steps,
      'keywords': keywords,
      'requiresPermission': null,
      'screenRef': screen,
      'anchors': [
        {'file': 'lib/x.dart', 'symbol': 'x'},
      ],
      'risk': risk,
      'phase': 1,
      'source': 'manual',
      'scenarios': <String>[],
      if (action != null) 'action': action,
      if (signoff != null) 'signoff': signoff,
    };

Map<String, Object?> _withheld() => {
      'status': 'withheld',
      'signed_by': 'المحاسب',
      'signed_on': '2026-12-12',
      'doc_ref': 'اختبار',
      'reason': 'قرار المحاسب: لا تنشر',
    };

Map<String, Object?> _signed(String sha) => {
      'status': 'signed',
      'text_sha256': sha,
      'signed_by': 'المحاسب',
      'signed_on': '2026-12-12',
      'doc_ref': 'اختبار',
    };

const String _closeTitle = 'كيف أقفل الشهر المحاسبي؟';
const String _closeBody = 'يُقفل الشهر من شاشة السنوات المالية بإقفال الفترة المفتوحة.';
const List<String> _closeSteps = [
  'افتح شاشة السنوات المالية ووسّع السنة.',
  'أقفل الفترات من الأقدم إلى الأحدث.',
];
const String _sealedTitle = 'كيف أختم دفتر الصندوق؟';
const String _sealedBody = 'يُختم دفتر الصندوق من شاشة الصناديق بعد مطابقة الرصيد.';
const List<String> _sealedSteps = ['افتح شاشة الصناديق.', 'اضغط «ختم الدفتر».'];

/// فهرس اختبار: بطاقة محجوبة، بطاقة عالية المخاطرة بلا سجل، بطاقة موقَّعة
/// بنصها (توقيع الاختبار لا السجل الحقيقي)، وبطاقات سليمة.
KbIndex _fixture({
  String sealedBody = _sealedBody,
  String? signedSha,
  String sealedRisk = 'high',
}) {
  final sha = signedSha ?? kbTextSha256(_sealedTitle, _sealedBody, _sealedSteps);
  final cards = [
    _card('screen.alpha', 'screen', 'شاشة ألفا', 'شاشة ألفا من النظام.',
        screen: 'alpha'),
    _card(_withheldId, 'procedure', 'كيف أطابق كل أجهزة المزامنة دفعة واحدة؟',
        'تضغط زر مطابقة الكل فتُطابق كل الأجهزة المزامَنة فوراً.',
        steps: ['افتح شاشة المزامنة.', 'اضغط «مطابقة الكل».'],
        keywords: ['مطابقة الكل', 'مزامنة الأجهزة'],
        screen: 'alpha',
        action: {
          'screenRef': 'alpha',
          'accepts': <String>[],
          'label': 'افتح شاشة ألفا',
        },
        signoff: _withheld()),
    _card(_highId, 'procedure', _closeTitle, _closeBody,
        steps: _closeSteps,
        keywords: ['إقفال الشهر', 'تسكير الشهر'],
        risk: 'high'),
    _card(_signedId, 'procedure', _sealedTitle, sealedBody,
        steps: _sealedSteps,
        keywords: ['ختم الدفتر', 'ختم الصندوق'],
        risk: sealedRisk,
        signoff: _signed(sha)),
    _card('concept.minor_unit', 'concept', 'ما معنى الوحدة الصغرى؟',
        'الوحدة الصغرى هي أصغر جزء تُحسب به العملة مثل الفلس والقرش.',
        keywords: ['الوحدات الصغرى', 'فلس', 'قرش']),
  ];
  return KbIndex.parse(encodeKb([for (final c in cards) KbCard.fromJson(c)]));
}

AssistantAnswer _ask(LocalRetrievalEngine e, String q,
        {String? pinned, Set<String> perms = const {}}) =>
    e.answer(q, AssistantContext(pinnedCardId: pinned, userPermissions: perms));

const String _sendAllQ = 'كيف أطابق كل أجهزة المزامنة دفعة واحدة؟';

void main() {
  group('canonical text fingerprint', () {
    test('golden value is frozen (changing the format voids every signature)',
        () {
      // القيمتان حُسبتا بخارج الحزمة (SHA-256 على بايتات الصيغة المعرَّفة).
      expect(
          kbTextSha256('كيف أقفل الشهر؟', 'يُقفل الشهر من شاشة السنوات المالية.',
              ['افتح الشاشة.', 'اضغط «إقفال».']),
          'ed083132613bd7e28bb0a62fc061486b5ff930d9d6b83ca5c42e82f1ac8cdeca');
      expect(kbTextSha256('abc', 'def', const []),
          '485a1ff0989ccf983f930cac49f27a68bdb4639a1551118c2a5a81d838caef2c');
    });

    test('does not depend on the JSON layout or on non-text fields', () {
      final a = KbCard.fromJson(_card('a.b', 'concept', 'ع', 'ن',
          steps: ['خ'], keywords: ['k1'], risk: 'low'));
      final b = KbCard.fromJson(_card('c.d', 'procedure', 'ع', 'ن',
          steps: ['خ'], keywords: ['k2', 'k3'], risk: 'high'));
      expect(kbCardTextSha256(a), kbCardTextSha256(b));
      expect(kbCardTextSha256(a), kbTextSha256('ع', 'ن', ['خ']));
    });

    test('one changed character, a moved step or an extra step changes it', () {
      final base = kbTextSha256('ع', 'نص', ['أ', 'ب']);
      expect(kbTextSha256('ع', 'نصّ', ['أ', 'ب']), isNot(base));
      expect(kbTextSha256('ع', 'نص', ['ب', 'أ']), isNot(base));
      expect(kbTextSha256('ع', 'نص', ['أ', 'ب', 'ج']), isNot(base));
      expect(kbTextSha256('ع', 'نص', ['أب']), isNot(base));
      // الحدود بين الحقول لا تلتبس: نقل نص من الجسم إلى العنوان يغيّر البصمة.
      expect(kbTextSha256('عن', 'ص', ['أ', 'ب']), isNot(base));
    });
  });

  group('signoff record', () {
    test('only the closed set of fields, with the required ones', () {
      expect(() => KbSignoff.fromJson({..._withheld(), 'extra': 1}, 'x'),
          throwsA(isA<KbFormatException>()));
      expect(() => KbSignoff.fromJson({..._signed('abc')}, 'x'),
          throwsA(isA<KbFormatException>()), reason: 'bad sha');
      expect(() => KbSignoff.fromJson({..._withheld()}..remove('reason'), 'x'),
          throwsA(isA<KbFormatException>()));
      expect(
          () => KbSignoff.fromJson(
              {..._withheld(), 'signed_on': '12/12/2026'}, 'x'),
          throwsA(isA<KbFormatException>()));
      final s = KbSignoff.fromJson(_withheld(), 'x');
      expect(s.toJson(), _withheld());
    });

    test('the registry accepts only the accountant authority', () {
      final ok = jsonEncode({'a.b': _withheld()});
      expect(parseSignoffRegistry(ok).keys, ['a.b']);
      final person = jsonEncode({
        'a.b': {..._withheld(), 'signed_by': 'فرد'}
      });
      expect(() => parseSignoffRegistry(person),
          throwsA(isA<KbFormatException>()));
      expect(() => parseSignoffRegistry('[]'),
          throwsA(isA<KbFormatException>()));
    });

    test('the sign-off survives kb.json (encode, parse) and is hashed', () {
      final i = _fixture();
      expect(i.byId(_withheldId)!.signoff!.status, KbSignoffStatus.withheld);
      final again = KbIndex.parse(encodeKb(i.cards));
      expect(again.contentHash, i.contentHash);
      // تغيير السجل يغيّر بصمة المحتوى (لا يمرّ تعديل خفي).
      final changed = _fixture(sealedRisk: 'high', signedSha: 'a' * 64);
      expect(changed.contentHash, isNot(i.contentHash));
    });
  });

  group('a withheld card is never returned or shown', () {
    final index = _fixture();
    final engine = LocalRetrievalEngine(index);

    test('the question that matches it gets the fixed neutral text only', () {
      final a = _ask(engine, _sendAllQ);
      expect(a.text, kWithheldNeutralText);
      expect(a.withheldCardId, _withheldId);
      expect(a.isUnknown, isFalse);
      expect(a.citations, isEmpty);
      expect(a.steps, isEmpty);
      expect(a.alternatives, isEmpty);
      expect(a.action, isNull);
      expect(a.suggestedScreenRef, isNull);
      expect(kWithheldNeutralText,
          'لم يُعتمد شرح هذا الموضوع بعد. راجع المحاسب أو مدير النظام.');
    });

    test('no key reaches it: title, keywords, body, steps, pin, any screen', () {
      final w = index.byId(_withheldId)!;
      final queries = <String>[
        w.title,
        ...w.keywords,
        ...w.steps,
        w.body,
        for (final k in w.keywords) 'كيف $k',
        for (final k in w.keywords) 'اشرح لي $k',
        'ما معنى ${w.keywords.first}',
      ];
      for (final q in queries) {
        for (final screen in [null, 'alpha']) {
          final ctx = AssistantContext(currentScreenId: screen);
          expect(engine.rank(q, ctx).map((r) => r.card.id),
              isNot(contains(_withheldId)),
              reason: q);
          final a = engine.answer(q, ctx);
          final shown = [
            a.text,
            ...a.steps,
            for (final c in a.citations) c.title,
            for (final c in a.alternatives) c.title,
          ].join('\n');
          expect(shown, isNot(contains(w.title)), reason: q);
          expect(shown, isNot(contains(w.body)), reason: q);
          for (final s in w.steps) {
            expect(shown, isNot(contains(s)), reason: q);
          }
          expect(a.citations.map((c) => c.cardId), isNot(contains(_withheldId)),
              reason: q);
          expect(a.action, isNull, reason: q);
        }
      }
      // تثبيت المستخدم لها (بديل «ربما تقصد») لا يتجاوز الحجب.
      final pinned = _ask(engine, w.keywords.first, pinned: _withheldId);
      expect(pinned.text, isNot(contains(w.body)));
      expect(pinned.citations, isEmpty);
    });

    test('a withheld card is never merged into another card answer', () {
      for (final q in ['مزامنة الأجهزة', 'مطابقة الكل', 'ختم الدفتر']) {
        final a = _ask(engine, q);
        expect(a.text, isNot(contains('تضغط زر مطابقة الكل')), reason: q);
      }
    });

    test('its title never appears as a permission or alternative name', () {
      final alts = _ask(engine, 'مطابقة الكل مزامنة الأجهزة');
      expect(alts.alternatives.map((c) => c.cardId),
          isNot(contains(_withheldId)));
    });
  });

  group('risk high without a valid sign-off', () {
    test('warn (the default today): shown with the existing warning line', () {
      expect(kUnsignedHighRiskPolicy, isA<UnsignedHighRiskPolicy>());
      final e = LocalRetrievalEngine(_fixture(),
          unsignedHighRisk: UnsignedHighRiskPolicy.warn);
      final a = _ask(e, _closeTitle, perms: {});
      expect(a.withheldCardId, isNull);
      expect(a.text, contains(_closeBody));
      expect(a.text, contains(kHighRiskWarning));
      expect(a.riskLevel, KbRisk.high);
      // وبطاقة withheld تبقى محجوبة تحت warn أيضاً.
      expect(_ask(e, _sendAllQ).text, kWithheldNeutralText);
    });

    test('neutral: blocked with the same neutral text and logged id', () {
      final e = LocalRetrievalEngine(_fixture(),
          unsignedHighRisk: UnsignedHighRiskPolicy.neutral);
      final a = _ask(e, _closeTitle);
      expect(a.text, kWithheldNeutralText);
      expect(a.withheldCardId, _highId);
      expect(a.text, isNot(contains(_closeBody)));
      expect(a.steps, isEmpty);
      expect(a.citations, isEmpty);
      expect(e.rank(_closeTitle, const AssistantContext()).map((r) => r.card.id),
          isNot(contains(_highId)));
    });

    test('low and medium risk cards without sign-off are untouched', () {
      final e = LocalRetrievalEngine(_fixture(),
          unsignedHighRisk: UnsignedHighRiskPolicy.neutral);
      final a = _ask(e, 'ما معنى الوحدة الصغرى؟');
      expect(a.withheldCardId, isNull);
      expect(a.citations.first.cardId, 'concept.minor_unit');
    });
  });

  group('a signed card shows only while its fingerprint matches', () {
    final neutral = UnsignedHighRiskPolicy.neutral;

    test('matching fingerprint: shown as is under neutral', () {
      final index = _fixture();
      expect(kbHasValidSignoff(index.byId(_signedId)!), isTrue);
      final a = _ask(LocalRetrievalEngine(index, unsignedHighRisk: neutral),
          _sealedTitle);
      expect(a.withheldCardId, isNull);
      expect(a.citations.first.cardId, _signedId);
      expect(a.text, contains(_sealedBody));
    });

    test('one changed character after signing: treated as unsigned', () {
      // نص مختلف بحرف واحد والبصمة القديمة نفسها.
      final index = _fixture(
        sealedBody: _sealedBody.replaceFirst('الصندوق', 'الصندوف'),
        signedSha: kbTextSha256(_sealedTitle, _sealedBody, _sealedSteps),
      );
      final c = index.byId(_signedId)!;
      expect(kbHasValidSignoff(c), isFalse);
      expect(kbSignoffIsStale(c), isTrue);
      final blocked = _ask(
          LocalRetrievalEngine(index, unsignedHighRisk: neutral), _sealedTitle);
      expect(blocked.text, kWithheldNeutralText);
      expect(blocked.withheldCardId, _signedId);
      // وتحت warn تُعرض مع التنبيه كأي بطاقة عالية المخاطرة غير موقَّعة.
      final warned = _ask(
          LocalRetrievalEngine(index,
              unsignedHighRisk: UnsignedHighRiskPolicy.warn),
          _sealedTitle);
      expect(warned.text, contains(kHighRiskWarning));
    });

    test('a wrong-case or malformed fingerprint never validates', () {
      expect(
          () => _fixture(
              signedSha: kbTextSha256(_sealedTitle, _sealedBody, _sealedSteps)
                  .toUpperCase()),
          throwsA(isA<KbFormatException>()));
    });

    test('a stale signature on a low-risk card does not hide it', () {
      final index = _fixture(sealedRisk: 'low', signedSha: 'b' * 64);
      final a = _ask(LocalRetrievalEngine(index, unsignedHighRisk: neutral),
          _sealedTitle);
      expect(a.withheldCardId, isNull);
      expect(a.text, contains(_sealedBody));
    });
  });

  group('the real registry', () {
    const withheld = <String>{
      'concept.close_types',
      'concept.einvoice_buyer_rules',
      'concept.sync_mark_all',
      'msg.not_tax_receipt',
      'msg.period_close_sequence',
      'msg.period_reopen_sequence',
      'msg.van_docs_rejected',
      'msg.year_close_open_periods',
      'msg.year_close_sequence',
      'perm.delete_fiscal_year',
      'perm.delete_posted_journal',
      'proc.c_einvoice_send_cancel',
      'proc.einvoice_activation',
      'proc.negative_stock_setting',
      'proc.unlink_device',
    };

    test('holds the 15 withheld cards and the 20 signed in round two', () {
      final text =
          utf8.decode(File('signoff/signoffs.json').readAsBytesSync());
      final reg = parseSignoffRegistry(text);
      final w = {
        for (final e in reg.entries)
          if (e.value.status == KbSignoffStatus.withheld) e.key,
      };
      final signed = {
        for (final e in reg.entries)
          if (e.value.status == KbSignoffStatus.signed) e.key,
      };
      expect(w, withheld);
      expect(signed, hasLength(20));
      expect(signed.intersection(withheld), isEmpty);
      for (final e in reg.entries) {
        expect(e.value.signedBy, 'المحاسب');
        if (e.value.status == KbSignoffStatus.withheld) {
          expect(e.value.reason,
              'قرار المحاسب: لا تنشر، بانتظار إعادة الكتابة أو التنفيذ');
        } else {
          expect(e.value.signedOn, '2026-12-14', reason: e.key);
          expect(e.value.docRef, 'replies_12_12/signoff_round2_final.docx',
              reason: e.key);
        }
      }
    });
  });
}
