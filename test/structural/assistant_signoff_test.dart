// المساعد الذكي (م-ح-46): آلية الاعتماد والحجب على قاعدة المعرفة الحقيقية.
//  - سجل الاعتماد (`packages/picpos_assistant/signoff/signoffs.json`) هو نفسه
//    ما في `assets/assistant/kb.json` (المولِّد ينقله).
//  - البطاقات الـ15 «لا تنشر» محجوبة، ولا بطاقة موقَّعة بعد.
//  - لا تعديل لنص موقَّع دون إعادة توقيع (بصمة النص القانونية).
//  - عند سياسة `neutral` تُحجب كل بطاقة `risk: high` بلا توقيع صالح، ولا مسار
//    (ترتيب، جواب، مقترحات، توجيه عميق، تثبيت) يكشف نص بطاقة محجوبة.
//  - يطبع عدد البطاقات عالية المخاطرة غير الموقَّعة (ما يبقى قبل `neutral`).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_assistant/picpos_assistant.dart';

const String _kbPath = 'assets/assistant/kb.json';
const String _registryPath = 'packages/picpos_assistant/signoff/signoffs.json';

/// قرار المحاسب «لا تنشر» (D:\qa\assistant_acct92\withheld_ids.txt).
const Set<String> _withheldIds = {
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

/// وقّعها المحاسب في الوثيقة الثانية (round2_results.json: approved).
const Set<String> _signedIds = {
  'msg.journal_unbalanced',
  'perm.override_credit_limit',
  'concept.db_recovery_code',
  'msg.backup_failed',
  'proc.company_logo_info',
  'concept.zero_cost_policy',
  'limit.branch_close_not_built',
  'proc.card_settlement',
  'msg.currency_change_blocked',
  'msg.reopen_permission_denied',
  'concept.minor_unit_balance',
  'msg.payment_exceeds_remaining',
  'proc.collect_on_invoice',
  'proc.create_purchase_invoice',
  'proc.operational_expense',
  'proc.receipt_voucher',
  'proc.credit_sale',
  'concept.return_vs_exchange',
  'proc.payment_methods_setup',
  'screen.profit_reports',
};

/// لم يوافق عليها المحاسب (round2_results.json: not_approved): لا تُمسّ.
const Set<String> _notApprovedIds = {
  'msg.period_locked_save',
  'concept.tax_lock',
  'proc.customer_refund',
  'perm.customer_refund',
  'concept.return_approval',
  'msg.no_invoice_return_cap',
  'limit.no_legal_advice',
};

String _read(String rel) =>
    utf8.decode(File(rel).readAsBytesSync()).replaceAll('\r\n', '\n');

void main() {
  late KbIndex index;
  late Map<String, KbSignoff> registry;

  setUpAll(() {
    index = KbIndex.parse(_read(_kbPath));
    registry = parseSignoffRegistry(_read(_registryPath));
  });

  group('the registry', () {
    test('names only existing cards and equals what kb.json carries', () {
      for (final id in registry.keys) {
        expect(index.byId(id), isNotNull, reason: 'unknown card $id');
      }
      for (final c in index.cards) {
        expect(c.signoff?.toJson(), registry[c.id]?.toJson(), reason: c.id);
      }
    });

    test('the 15 "do not publish" cards are withheld; signed = the 20 only', () {
      final withheld = {
        for (final c in index.cards)
          if (kbIsWithheld(c)) c.id,
      };
      expect(withheld, _withheldIds);
      final signed = {
        for (final c in index.cards)
          if (c.signoff?.status == KbSignoffStatus.signed) c.id,
      };
      expect(signed, _signedIds);
    });

    test('each of the 20 is signed by the accountant and its fingerprint '
        'matches its text', () {
      expect(_signedIds, hasLength(20));
      for (final id in _signedIds) {
        final c = index.byId(id)!;
        final s = c.signoff!;
        expect(s.status, KbSignoffStatus.signed, reason: id);
        expect(s.signedBy, kSignoffAuthority, reason: id);
        expect(s.signedOn, '2026-12-14', reason: id);
        expect(s.docRef, 'replies_12_12/signoff_round2_final.docx', reason: id);
        expect(s.textSha256, kbCardTextSha256(c), reason: id);
        expect(kbHasValidSignoff(c), isTrue, reason: id);
        expect(kbSignoffIsStale(c), isFalse, reason: id);
      }
    });

    test('the 7 cards the accountant did not approve stay unsigned', () {
      for (final id in _notApprovedIds) {
        final c = index.byId(id)!;
        expect(c.signoff, isNull, reason: id);
        expect(kbHasValidSignoff(c), isFalse, reason: id);
        expect(registry.containsKey(id), isFalse, reason: id);
      }
      expect(_signedIds.intersection(_notApprovedIds), isEmpty);
    });

    test('a signed card text in kb.json equals its hand-written card file '
        '(the hand-written card wins over a generated one)', () {
      final files = {
        for (final f in Directory('packages/picpos_assistant/cards')
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.json')))
          KbCard.fromJson(jsonDecode(_read(f.path))).id:
              KbCard.fromJson(jsonDecode(_read(f.path))),
      };
      for (final id in _signedIds) {
        final file = files[id];
        expect(file, isNotNull, reason: '$id has no hand-written card file');
        final c = index.byId(id)!;
        expect(c.source, KbSource.manual, reason: id);
        expect(c.title, file!.title, reason: id);
        expect(c.body, file.body, reason: id);
        expect(c.steps, file.steps, reason: id);
        expect(kbCardTextSha256(c), kbCardTextSha256(file), reason: id);
      }
    });

    test('mutations: one changed character, an old text, a dropped signature '
        'line each invalidate a signed card', () {
      for (final id in _signedIds) {
        final c = index.byId(id)!;
        final json = Map<String, Object?>.from(c.toJson());
        // (1) حرف واحد في body.
        final body = c.body;
        final altered = Map<String, Object?>.from(json)
          ..['body'] = '${body.substring(0, body.length - 1)}x';
        final k1 = KbCard.fromJson(altered);
        expect(kbHasValidSignoff(k1), isFalse, reason: '$id: one char');
        expect(kbSignoffIsStale(k1), isTrue, reason: '$id: one char');
        // (2) إعادة نص قديم: نص بلا آخر جملة.
        final cut = body.lastIndexOf('. ');
        if (cut > 0) {
          final old = Map<String, Object?>.from(json)
            ..['body'] = body.substring(0, cut + 1);
          expect(kbHasValidSignoff(KbCard.fromJson(old)), isFalse,
              reason: '$id: older text');
        }
        // (3) إزالة سطر التوقيع من السجل.
        final stripped = Map<String, Object?>.from(json)..remove('signoff');
        final k3 = KbCard.fromJson(stripped);
        expect(k3.signoff, isNull, reason: id);
        expect(kbHasValidSignoff(k3), isFalse, reason: '$id: no signoff line');
        if (c.risk == KbRisk.high) {
          expect(kbIsBlocked(k3, UnsignedHighRiskPolicy.neutral), isTrue,
              reason: id);
        }
        // وسليمة كما هي.
        expect(kbHasValidSignoff(c), isTrue, reason: id);
      }
      // إعادة النص القديم الحرفي لبطاقة مولَّدة سابقاً (journal_unbalanced).
      final j = index.byId('msg.journal_unbalanced')!;
      const oldBody = 'قالب رسالة (بلا قيم): خطأ في قيد اليومية: المدين '
          '({مجموع المدين}) لا يساوي الدائن ({مجموع الدائن}) — المرجع: '
          '{نوع المرجع}، الباقي بالوحدات الصغرى: {الباقي}. يُرفض حفظ القيد '
          'عندما يختلف مجموع المدين عن مجموع الدائن بعد تقريب كل سطر.';
      expect(kbTextSha256(j.title, oldBody, const []), isNot(j.signoff!.textSha256));
    });

    test('no edit of a signed text without re-signing', () {
      final stale = [
        for (final c in index.cards)
          if (kbSignoffIsStale(c))
            '${c.id}: signed ${c.signoff!.textSha256} now ${kbCardTextSha256(c)}',
      ];
      expect(stale, isEmpty,
          reason: 'the text changed after the accountant signed it: re-sign '
              '(tool/signoff_fingerprint.dart) or revert the text');
    });

    test('a manual card file never carries its own sign-off', () {
      for (final f in Directory('packages/picpos_assistant/cards')
          .listSync()
          .whereType<File>()) {
        expect(_read(f.path), isNot(contains('"signoff"')), reason: f.path);
      }
    });
  });

  group('under the neutral policy', () {
    late LocalRetrievalEngine engine;
    late List<KbCard> blocked;
    late Set<String> admin;

    setUpAll(() {
      engine = LocalRetrievalEngine(index,
          unsignedHighRisk: UnsignedHighRiskPolicy.neutral);
      blocked = [
        for (final c in index.cards)
          if (engine.isBlocked(c)) c,
      ];
      admin = goldenPermissions('admin', index);
    });

    test('every unsigned high-risk card is blocked (and count printed)', () {
      final highUnsigned = [
        for (final c in index.cards)
          if (c.risk == KbRisk.high && !kbHasValidSignoff(c)) c,
      ];
      final highUnsignedNotWithheld =
          highUnsigned.where((c) => !kbIsWithheld(c)).length;
      // ignore: avoid_print
      print('ASSIST1: unsigned high-risk cards = ${highUnsigned.length} '
          '(${highUnsigned.length - highUnsignedNotWithheld} of them withheld, '
          '$highUnsignedNotWithheld still waiting for a signature); '
          'withheld in total = ${_withheldIds.length}; '
          'blocked under neutral = ${blocked.length} of ${index.count}');
      for (final c in highUnsigned) {
        expect(engine.isBlocked(c), isTrue, reason: c.id);
        // السؤال بعنوانها لا يكشف نصها ولا يستشهد بها.
        final a = engine.answer(c.title, AssistantContext(userPermissions: admin));
        expect(a.citations.map((x) => x.cardId), isNot(contains(c.id)),
            reason: c.id);
      }
      for (final c in index.cards) {
        final expectBlocked = kbIsWithheld(c) ||
            (c.risk == KbRisk.high && !kbHasValidSignoff(c));
        expect(engine.isBlocked(c), expectBlocked, reason: c.id);
      }
      expect(blocked.length, greaterThanOrEqualTo(_withheldIds.length));
      final signedHigh =
          _signedIds.where((id) => index.byId(id)!.risk == KbRisk.high).length;
      // ASSIST-1 تركت 64؛ كل موقَّعة عالية المخاطرة تنقص واحدة.
      // ignore: avoid_print
      print('ASSIST2: signed high-risk among the 20 = $signedHigh; '
          'unsigned high-risk now = ${highUnsigned.length} '
          '(was 64; expected ${64 - signedHigh})');
      expect(highUnsigned.length, lessThanOrEqualTo(64 - signedHigh));
      for (final id in _signedIds) {
        expect(engine.isBlocked(index.byId(id)!), isFalse,
            reason: 'a validly signed card is shown under neutral: $id');
      }
    });

    test('no path reveals a blocked card: rank, answer, pin, alternatives', () {
      final ctx = AssistantContext(userPermissions: admin);
      for (final c in blocked) {
        final texts = <String>{
          c.title,
          c.keywords.isEmpty ? c.title : c.keywords.first,
          for (final k in c.keywords.take(3)) 'كيف $k',
          for (final k in c.keywords.take(2)) 'اشرح لي $k',
        };
        for (final q in texts) {
          expect(engine.rank(q, ctx).map((r) => r.card.id), isNot(contains(c.id)),
              reason: '${c.id} via "$q"');
          for (final pin in [null, c.id]) {
            final a = engine.answer(
                q,
                AssistantContext(
                    userPermissions: admin,
                    pinnedCardId: pin,
                    availableScreenRefs: null));
            final ids = [
              for (final x in a.citations) x.cardId,
              for (final x in a.alternatives) x.cardId,
            ];
            expect(ids, isNot(contains(c.id)), reason: '${c.id} via "$q"');
            final shown = [
              a.text,
              ...a.steps,
              for (final x in [...a.citations, ...a.alternatives]) x.title,
              a.action?.label ?? '',
            ].join('\n');
            expect(shown, isNot(contains(c.body)), reason: '${c.id} "$q"');
            for (final s in c.steps) {
              expect(shown, isNot(contains(s)), reason: '${c.id} "$q"');
            }
            if (a.withheldCardId != null) {
              expect(a.text, kWithheldNeutralText);
              expect(a.action, isNull);
              expect(a.steps, isEmpty);
              expect(a.suggestedScreenRef, isNull);
            }
          }
        }
      }
    });

    test('a blocked card with a deep link gives no action', () {
      final withAction = blocked.where((c) => c.action != null).toList();
      for (final c in withAction) {
        final a = engine.answer(c.title,
            AssistantContext(userPermissions: admin, now: DateTime(2026, 3, 18)));
        if (a.withheldCardId == c.id) {
          expect(a.action, isNull, reason: c.id);
        } else {
          expect(a.citations.map((x) => x.cardId), isNot(contains(c.id)));
        }
      }
    });
  });

  test('the default engine uses the package policy constant', () {
    expect(LocalRetrievalEngine(index).unsignedHighRisk, kUnsignedHighRiskPolicy);
  });

  test('only the engine plumbing touches the knowledge base in lib/', () {
    // نقطة الاستهلاك الوحيدة لنص البطاقات هي المحرك (الذي يطبّق الحجب)؛
    // واجهة التطبيق تتلقى AssistantAnswer فقط. ملف جديد يلمس الفهرس أو
    // البطاقة مباشرة يجب أن يمرّ على هذا الاختبار ويُراجَع حجبه.
    const allowed = {
      'lib/data/providers/assistant_providers.dart',
      'lib/services/assistant/assistant_kb_engine.dart',
    };
    final token = RegExp(r'\bKbCard\b|\bKbIndex\b|assistantKbIndexProvider|'
        r'assets/assistant/kb\.json|\.index\.cards|\.index\.byId');
    final hits = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final p = f.path.replaceAll('\\', '/');
      if (token.hasMatch(_read(p)) && !allowed.contains(p)) hits.add(p);
    }
    expect(hits, isEmpty,
        reason: 'new consumers of card text must go through the engine');
  });
}
