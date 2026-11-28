// P4-ج — «سند القبض بشيك» ذرّيّ: السندُ والأوراقُ والخصمُ معاً أو لا شيء.
//
// المقيس على قاعدة حقيقيّة (SQLCipher عبر البوابة): `createChequeReceipt` في
// معاملةٍ واحدة. والعيبُ القديم مُثبَتٌ بأرقامه في المجموعة الأولى: المسارُ الذي
// كان الحوارُ يسلكه (سندٌ ثمّ ورقةٌ فورقةٌ بلا معاملةٍ جامعة) يترك حالةً نصفيّة
// عند فشل ورقةٍ في المنتصف.
//
// الأرقام: عميلٌ برصيد ١٠٠٠، شيكان ٤٠٠ + ٣٥٠ (صافي ٧٥٠)، خصمٌ ٥٠ ⇒ التحصيلُ
// الإجماليُّ ٨٠٠ والرصيدُ المتوقَّع ٢٠٠.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/cheque_receipt_jes.dart';
import 'package:picpos_erp/services/cheque_receipt_service.dart';

const _tables = [
  'safe_transactions',
  'commercial_papers',
  'journal_entries',
  'journal_entry_lines',
  'paper_status_history',
  'sync_outbox',
];

void main() {
  late AppDatabase db;
  late int safeId;
  late int partyId;

  setUp(() async {
    db = AppDatabase.forTesting();
    await _clear(db);
    await db.syncDefaultAccounts();
    await _seedFiscalYear(db);
    safeId = await db.into(db.safes).insert(SafesCompanion.insert(
          name: 'الصندوق',
          balance: const Value(500),
          isDefault: const Value(true),
          safeType: const Value('cash'),
        ));
    partyId = await db.insertParty(PartiesCompanion.insert(
        name: 'عميل الشيك', isCustomer: const Value(true)));
    await db.adjustPartyBalance(partyId, 1000);
  });

  tearDown(() => db.close());

  ChequeReceiptRequest request({
    String gid = 'cr-gid-1',
    List<(String, double)> cheques = const [('CH-1', 400), ('CH-2', 350)],
    double discount = 50,
    int? party,
    int? lineParty,
    bool useDefaultParty = true,
  }) {
    final p = useDefaultParty ? partyId : party;
    final lp = useDefaultParty ? partyId : lineParty;
    return ChequeReceiptRequest(
      globalId: gid,
      safeId: safeId,
      category: 'customer_payment',
      partyId: p,
      description: 'تحصيل بشيكات',
      discount: discount,
      lines: [
        for (final c in cheques)
          ChequeReceiptLine(
            number: c.$1,
            amount: c.$2,
            dueDate: DateTime.now().add(const Duration(days: 30)),
            issueDate: DateTime.now(),
            bankName: 'بنك القياس',
            partyId: lp,
            notes: 'ترحيل تلقائي',
          ),
      ],
    );
  }

  Future<Map<String, Object>> snapshot() async => {
        for (final t in _tables) t: await _count(db, t),
        'safe': await _safeBalance(db, safeId),
        'party': await _partyBalance(db, partyId),
      };

  group('🔴 المسارُ القديم — العيبُ مُثبَتٌ بالأرقام', () {
    test('ورقةٌ ثانيةٌ تفشل بعد السند والخصم ⇒ حالةٌ نصفيّة: خُصم ٤٥٠ وورقةٌ واحدة',
        () async {
      // ما كان الحوارُ يفعله حرفياً: كلُّ خطوةٍ بمعاملتها، وفشلُ ورقةٍ يُبتلَع.
      await db.createCommercialPaper(
        paperNumber: 'CH-2',
        type: 'cheque',
        direction: 'received',
        partyId: partyId,
        amount: 10,
        issueDate: DateTime.now(),
        dueDate: DateTime.now(),
      ); // الشيكُ ٢ موجودٌ مسبقاً ⇒ سيفشل مكرَّراً (رصيد العميل ١٠٠٠ − ١٠ = ٩٩٠)
      final before = await snapshot();
      expect(before['party'], closeTo(990, 1e-9));

      final voucherId = await db.createReceiptVoucher(
        amount: 750,
        category: 'customer_payment',
        discount: 50,
        partyId: partyId,
        safeId: null,
        skipJournalEntry: true,
        skipSafeTransaction: true,
        chequeVoucherSafeId: safeId,
      );
      await ChequeReceiptJEs.postDiscountAllowedJournalEntry(
          db: db, partyId: partyId, discountAmount: 50);
      await db.createCommercialPaper(
        paperNumber: 'CH-1',
        type: 'cheque',
        direction: 'received',
        partyId: partyId,
        amount: 400,
        issueDate: DateTime.now(),
        dueDate: DateTime.now(),
        sourceVoucherId: voucherId,
      );
      Object? failure;
      try {
        await db.createCommercialPaper(
          paperNumber: 'CH-2',
          type: 'cheque',
          direction: 'received',
          partyId: partyId,
          amount: 350,
          issueDate: DateTime.now(),
          dueDate: DateTime.now(),
          sourceVoucherId: voucherId,
        );
      } catch (e) {
        failure = e;
      }
      expect(failure, isNotNull, reason: 'الورقةُ الثانيةُ مكرَّرةٌ فتفشل');

      // الحوارُ القديم كان يعرض «نجاح» هنا — والحالةُ:
      expect((await snapshot())['safe_transactions'],
          (before['safe_transactions'] as int) + 1,
          reason: 'السندُ بقي مكتوباً');
      expect(await _count(db, 'commercial_papers'), 2,
          reason: 'الورقةُ ١ (٤٠٠) كُتبت + السابقة؛ الورقةُ ٢ (٣٥٠) لم تُكتب');
      // خُصم من العميل ٥٠ (الخصم) + ٤٠٠ (الورقة ١) = ٤٥٠ ⇒ ٩٩٠ − ٤٥٠ = ٥٤٠،
      // والمفروضُ ٩٩٠ − ٨٠٠ = ١٩٠ لو اكتمل، أو ٩٩٠ لو لم يُكتَب شيء.
      expect(await _partyBalance(db, partyId), closeTo(540, 1e-9),
          reason: 'مبلغٌ خُصم من العميل دون ورقةٍ تقابله');
    });
  });

  group('✅ الجديد — (أ) سند + شيكان ناجح', () {
    test('صفُّ سندٍ واحد وورقتان وقيدُ خصمٍ واحد والرصيد = قبل − (شيكات + خصم)',
        () async {
      final beforeSafe = await _safeBalance(db, safeId);
      final res = await db.createChequeReceipt(request());

      expect(res.duplicate, isFalse);
      expect(res.paperIds, hasLength(2));
      expect(res.voucherNumber, isNotEmpty);

      final vouchers = await db.select(db.safeTransactions).get();
      expect(vouchers, hasLength(1), reason: 'صفُّ سندٍ واحد');
      expect(vouchers.single.transactionType, 'cheque_voucher');
      expect(vouchers.single.amount, closeTo(750, 1e-9));
      // (صفُّ سندِ الشيك مستنديٌّ يحمل المبلغَ وحدَه؛ الخصمُ في قيده لا في صفّه.)
      expect(vouchers.single.id, res.voucherId);

      final papers = await (db.select(db.commercialPapers)
            ..orderBy([(p) => OrderingTerm.asc(p.id)]))
          .get();
      expect(papers.map((p) => p.paperNumber), ['CH-1', 'CH-2']);
      expect(papers.map((p) => p.amount), [400, 350]);
      expect(papers.every((p) => p.status == 'pending'), isTrue,
          reason: 'حالةُ الاستلام كما هي');
      expect(papers.every((p) => p.sourceVoucherId == res.voucherId), isTrue,
          reason: 'كلُّ ورقةٍ تحمل سندَها');

      final discountJes = await db.customSelect(
          "SELECT COUNT(*) AS v FROM journal_entries WHERE reference_type = 'receipt_voucher_discount'").getSingle();
      expect(discountJes.data['v'], 1, reason: 'قيدُ خصمٍ واحد');

      // الرصيد: ١٠٠٠ − (٤٠٠ + ٣٥٠ + ٥٠) = ٢٠٠
      expect(await _partyBalance(db, partyId), closeTo(200, 1e-9));
      expect(await _safeBalance(db, safeId), closeTo(beforeSafe, 1e-9),
          reason: 'الشيكُ لا يحرّك الخزنة');
    });

    test('الرصيدُ = الأستاذ (قيودُ العميل) = كشف الحساب — بلا خصم', () async {
      await db.createChequeReceipt(request(discount: 0));
      final balanceDelta = (await _partyBalance(db, partyId)) - 1000;
      expect(balanceDelta, closeTo(-750, 1e-9));
      expect(await _ledgerDelta(db, partyId), closeTo(-750, 1e-9),
          reason: 'الأستاذ يخالف الرصيد');
      expect(await _statementDelta(db, partyId), closeTo(-750, 1e-9),
          reason: 'كشف الحساب يخالف الرصيد');
    });

    test(
        'مع الخصم: الرصيدُ = الأستاذ (−٨٠٠)، وكشفُ الحساب −٧٥٠ (العيب 9: الخصمُ غائبٌ عنه — موثَّق لا مُصلَح)',
        () async {
      await db.createChequeReceipt(request());
      expect((await _partyBalance(db, partyId)) - 1000, closeTo(-800, 1e-9));
      expect(await _ledgerDelta(db, partyId), closeTo(-800, 1e-9));
      // DEFECT-141: سندُ الشيك مستثنىً من الكشف بنوعه فيسقط معه سطرُ الخصم.
      // لو أُصلح العيبُ صار هذا −٨٠٠ وانقلب هذا الاختبارُ أحمرَ عمداً ليُحدَّث.
      expect(await _statementDelta(db, partyId), closeTo(-750, 1e-9));
    });
  });

  group('✅ (ب) فشلُ شيكٍ لاحق ⇒ لا شيءَ يبقى', () {
    Future<void> expectNothingLeft(
        Future<void> Function() act, Matcher failure) async {
      final before = await snapshot();
      await expectLater(act(), throwsA(failure));
      expect(await snapshot(), before,
          reason: 'بقي أثرٌ: سند/ورقة/قيد/خصم/خزنة/رصيد');
    }

    test('رقمُ شيكٍ ثالثٍ مكرَّرٌ مع ورقةٍ سابقة ⇒ تراجعُ الأوراق الأولى والسندِ والخصم',
        () async {
      await db.createCommercialPaper(
        paperNumber: 'CH-3',
        type: 'cheque',
        direction: 'received',
        partyId: partyId,
        amount: 10,
        issueDate: DateTime.now(),
        dueDate: DateTime.now(),
      );
      await expectNothingLeft(
        () => db.createChequeReceipt(request(
            cheques: const [('CH-1', 400), ('CH-2', 350), ('CH-3', 100)])),
        isA<Exception>(),
      );
      expect(await _count(db, 'commercial_papers'), 1);
      expect(await _count(db, 'safe_transactions'), 0);
      expect(await _partyBalance(db, partyId), closeTo(990, 1e-9));
    });

    test('حسابُ أوراق القبض غيرُ مربوط ⇒ رفضٌ بلا أثر', () async {
      // فكُّ الربط: لا صفَّ في account_mappings ولا حسابَ بالرمز الافتراضيّ.
      final code = AccountingDao.accountPurposes['notes_receivable']!;
      await db.customStatement(
          "DELETE FROM account_mappings WHERE purpose = 'notes_receivable'");
      await db.customStatement(
          "UPDATE accounts SET code = 'X' || code WHERE code = '$code'");
      await expectNothingLeft(
          () => db.createChequeReceipt(request()), isA<ChequeReceiptException>());
    });

    test('فترةٌ (سنةٌ مالية) مقفلة ⇒ رفضٌ بلا أثر', () async {
      await db.customStatement('UPDATE fiscal_years SET is_closed = 1');
      await expectNothingLeft(
          () => db.createChequeReceipt(request()), isA<Exception>());
    });

    test('خزينةٌ غيرُ موجودة ⇒ رفضٌ بلا أثر', () async {
      await expectNothingLeft(
        () => db.createChequeReceipt(ChequeReceiptRequest(
          globalId: 'cr-nosafe',
          safeId: 987654,
          category: 'customer_payment',
          partyId: partyId,
          lines: [
            ChequeReceiptLine(
                number: 'Z-1',
                amount: 100,
                dueDate: DateTime.now(),
                issueDate: DateTime.now(),
                partyId: partyId),
          ],
        )),
        isA<ChequeReceiptException>(),
      );
    });
  });

  group('✅ (ج) إعادةُ الإرسال بنفس globalId', () {
    test('ترجع السندَ نفسَه ولا تكرّر سنداً ولا ورقةً ولا قيداً ولا خصماً', () async {
      final first = await db.createChequeReceipt(request());
      final after = await snapshot();
      final again = await db.createChequeReceipt(request());
      expect(again.duplicate, isTrue);
      expect(again.voucherId, first.voucherId);
      expect(again.voucherNumber, first.voucherNumber);
      expect(again.paperIds, first.paperIds);
      expect(await snapshot(), after);
      // حتى لو تغيّرت الأرقامُ في إعادة الإرسال: السندُ القائمُ هو الجواب.
      final other = await db.createChequeReceipt(
          request(cheques: const [('CH-9', 999)], discount: 0));
      expect(other.voucherId, first.voucherId);
      expect(await snapshot(), after);
    });
  });

  group('✅ (د) الطرفُ الغائب يُرفَض بلا أثر', () {
    for (final (name, req) in <(String, ChequeReceiptRequest Function())>[
      ('partyId الغائب للسند',
          () => request(useDefaultParty: false, party: null, lineParty: partyId)),
      ('partyId الغائب للشيك',
          () => request(useDefaultParty: false, party: partyId, lineParty: null)),
      ('partyId صفر (كان `?? 0`)',
          () => request(useDefaultParty: false, party: partyId, lineParty: 0)),
    ]) {
      test(name, () async {
        final before = await snapshot();
        final f = expectLater(
            db.createChequeReceipt(req()),
            throwsA(isA<ChequeReceiptException>().having(
                (e) => e.message, 'الرسالة', contains('العميل'))));
        await f;
        expect(await snapshot(), before);
      });
    }

    test('شيكان بنفس الرقم في السند الواحد ⇒ رفضٌ مسبق', () async {
      final before = await snapshot();
      await expectLater(
          db.createChequeReceipt(
              request(cheques: const [('A', 100), ('A', 200)])),
          throwsA(isA<ChequeReceiptException>()));
      expect(await snapshot(), before);
    });
  });
}

Future<int> _count(AppDatabase db, String table) async =>
    (await db.customSelect('SELECT COUNT(*) AS v FROM $table').getSingle())
        .data['v'] as int;

Future<double> _safeBalance(AppDatabase db, int id) async =>
    (await (db.select(db.safes)..where((s) => s.id.equals(id))).getSingle())
        .balance;

Future<double> _partyBalance(AppDatabase db, int id) async =>
    (await (db.select(db.parties)..where((p) => p.id.equals(id))).getSingle())
        .balance;

/// حركةُ حساب العميل في الأستاذ: Σمدين − Σدائن (حسابُه الفرعيّ أو ذمم العملاء).
Future<double> _ledgerDelta(AppDatabase db, int partyId) async {
  final party =
      await (db.select(db.parties)..where((p) => p.id.equals(partyId))).getSingle();
  var accountId = party.accountId;
  if (accountId == null) {
    final code = await db.getMappedAccountCode(
        'receivables', AccountingDao.accountPurposes['receivables']!);
    accountId = (await db.getAccountByCode(code))!.id;
  }
  final row = await db.customSelect(
    'SELECT COALESCE(SUM(l.debit), 0) - COALESCE(SUM(l.credit), 0) AS v '
    'FROM journal_entry_lines l WHERE l.account_id = ?',
    variables: [Variable<int>(accountId)],
  ).getSingle();
  return (row.data['v'] as num).toDouble();
}

/// صافي كشف الحساب: Σمدين − Σدائن (عميل).
Future<double> _statementDelta(AppDatabase db, int partyId) async {
  final entries = await db.getPartyStatement(partyId);
  return entries.fold<double>(0, (s, e) => s + e.debit - e.credit);
}

Future<void> _seedFiscalYear(AppDatabase db) async {
  final now = DateTime.now();
  await db.into(db.fiscalYears).insert(FiscalYearsCompanion.insert(
        name: '${now.year}',
        startDate: DateTime(now.year, 1, 1),
        endDate: DateTime(now.year, 12, 31),
        isClosed: const Value(false),
      ));
}

Future<void> _clear(AppDatabase db) async {
  await db.delete(db.journalEntryLines).go();
  await db.delete(db.journalEntries).go();
  await db.delete(db.safeTransactions).go();
  await db.delete(db.commercialPapers).go();
  await db.delete(db.accountingPeriods).go();
  await db.delete(db.fiscalYears).go();
  await db.delete(db.accountMappings).go();
  await db
      .update(db.safes)
      .write(const SafesCompanion(linkedAccountId: Value(null)));
  await db.delete(db.safes).go();
  await db.delete(db.parties).go();
}
