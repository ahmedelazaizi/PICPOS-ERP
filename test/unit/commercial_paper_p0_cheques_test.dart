// P-0 — قلب ما نُفِّذ في 201 على الشيكات ليوافق قرارات المحاسب والإدارة المعتمدة.
//
// المراجع: .agents/qa/schema_202_design_v4.md §8 و§10-و، وردّ المحاسب:
//   D:\qa\replies_29_11\summary.txt  س-ج2/س-ج3: «لا يوجد إلغاء شيك مطلقاً … لا إيداع
//   للمظهر قبل استرجاعه، ولا تحصيل جزئي»، و D:\qa\replies_28_11\accountant_reply.txt
//   م10: «التظهير: مدين المورد، دائن صندوق الشيكات … تحصيل المورد تحديث حالة فقط
//   بلا حركة نقدية. يبقى غير محصل حتى التأكيد».
//
// البنود هنا: (ب) انتقالات المظهَّر، (ج) «مرتد ← حافظة»، (د) reissueToParty،
// ومعها حراسة الواجهة/المضيف/المعترض لإلغاء المستلمة (أ). اختبارات الإلغاء في
// الـDAO نفسه في commercial_paper_p4b1a_test.dart (مجموعة د-1).

import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/offline_sync_worker.dart';

void main() {
  late AppDatabase db;
  late int customerId;
  late int supplierId;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    final actor = await (db.select(db.users)..where((u) => u.id.equals(1)))
        .getSingleOrNull();
    if (actor == null) {
      await db.into(db.users).insert(UsersCompanion.insert(
          id: const Value(1),
          username: 'usr1',
          passwordHash: 'x',
          displayName: 'U1'));
    }
    customerId = await db.insertParty(PartiesCompanion.insert(
        name: 'عميل P0', isCustomer: const Value(true)));
    supplierId = await db.insertParty(PartiesCompanion.insert(
        name: 'مورد P0',
        isCustomer: const Value(false),
        isSupplier: const Value(true)));
  });

  tearDown(() => db.close());

  // ── أدوات ────────────────────────────────────────────────────────────────
  Future<double> sum(String sql, [List<Object?> args = const []]) async {
    final r = await db
        .customSelect(sql, variables: [for (final a in args) Variable(a)])
        .getSingle();
    return (r.data.values.first as num?)?.toDouble() ?? 0;
  }

  Future<double> ledger(int accountId) => sum(
      'SELECT COALESCE(SUM(l.debit - l.credit),0) FROM journal_entry_lines l '
      'JOIN journal_entries e ON e.id = l.entry_id '
      'WHERE l.account_id = ? AND e.is_deleted = 0',
      [accountId]);

  Future<double> partyBalance(int pid) async =>
      (await db.getPartyById(pid))!.balance;

  Future<int> partyAccountId(int pid) async =>
      (await db.getPartyById(pid))!.accountId!;

  Future<double> partyLedger(int pid) async => ledger(await partyAccountId(pid));

  Future<double> notesReceivable() async =>
      ledger((await db.getAccountByCode('1123'))!.id);

  Future<int> newPaper(double amount,
      {String direction = 'received', String no = 'CHQ-P0'}) {
    return db.createCommercialPaper(
      paperNumber: no,
      type: 'cheque',
      direction: direction,
      partyId: direction == 'received' ? customerId : supplierId,
      amount: amount,
      issueDate: DateTime(2026, 11, 1),
      dueDate: DateTime(2026, 12, 1),
    );
  }

  Future<void> go(int paperId, String status) => db.changePaperStatus(
      paperId: paperId, newStatus: status, changedBy: 1);

  Future<List<String>> jeGids(int paperId) async {
    final rows = await (db.select(db.journalEntries)
          ..where((e) =>
              e.referenceType.equals('commercial_paper') &
              e.referenceId.equals(paperId) &
              e.isDeleted.equals(false)))
        .get();
    return [for (final r in rows) r.globalId ?? ''];
  }

  Future<List<({double debit, double credit, int accountId})>> linesOfPaper(
      int paperId, String verbSuffix) async {
    final je = await (db.select(db.journalEntries)
          ..where((e) =>
              e.referenceType.equals('commercial_paper') &
              e.referenceId.equals(paperId) &
              e.globalId.like('%-$verbSuffix') &
              e.isDeleted.equals(false)))
        .getSingleOrNull();
    if (je == null) return [];
    final ls = await (db.select(db.journalEntryLines)
          ..where((l) => l.entryId.equals(je.id)))
        .get();
    return [
      for (final l in ls)
        (debit: l.debit, credit: l.credit, accountId: l.accountId)
    ];
  }

  // ══════════════════════════════════════════════════════════════════════
  // (ب) انتقالات المظهَّر المباشرة
  // ══════════════════════════════════════════════════════════════════════
  // رد المحاسب 29-11 س-ج3: «لا إيداع للمظهر قبل استرجاعه، ولا تحصيل جزئي»،
  // وفصل الإيداع والتحصيل والسحب؛ ورد 28-11 م10: تحصيل المورد تحديث حالة فقط.
  group('ب انتقالات المظهَّر: لا إيداع ولا تحصيل ولا إلغاء مباشر', () {
    Future<int> endorsedPaper(double amount) async {
      final id = await newPaper(amount);
      await db.changePaperStatus(
          paperId: id,
          newStatus: 'endorsed',
          changedBy: 1,
          endorsedToPartyId: supplierId);
      return id;
    }

    for (final target in [
      'deposited',
      'deposited_for_collection',
      'cashed',
      'collected',
    ]) {
      test('endorsed ← $target مرفوض (StateError) بلا أي أثر', () async {
        final id = await endorsedPaper(300);
        final custBal = await partyBalance(customerId);
        final supBal = await partyBalance(supplierId);
        final custLedger = await partyLedger(customerId);
        final supLedger = await partyLedger(supplierId);
        final nr = await notesReceivable();
        final gids = await jeGids(id);
        final hist = (await db.getPaperHistory(id)).length;
        final cash = await sum(
            "SELECT COALESCE(SUM(balance),0) FROM safes WHERE safe_type = 'cash'");
        final bank = await sum(
            "SELECT COALESCE(SUM(balance),0) FROM safes WHERE safe_type = 'bank'");

        await expectLater(go(id, target), throwsA(isA<StateError>()),
            reason: 'التظهير ← $target غير مسموح (رد المحاسب 29-11 س-ج3)');

        expect((await db.getCommercialPaper(id))!.status, 'endorsed');
        expect(await partyBalance(customerId), closeTo(custBal, 0.001));
        expect(await partyBalance(supplierId), closeTo(supBal, 0.001));
        expect(await partyLedger(customerId), closeTo(custLedger, 0.001));
        expect(await partyLedger(supplierId), closeTo(supLedger, 0.001));
        expect(await notesReceivable(), closeTo(nr, 0.001));
        expect(await jeGids(id), gids);
        expect((await db.getPaperHistory(id)).length, hist);
        expect(
            await sum(
                "SELECT COALESCE(SUM(balance),0) FROM safes WHERE safe_type = 'cash'"),
            cash,
            reason: 'لا يدخل نقدنا عند «تحصيل» المظهَّر');
        expect(
            await sum(
                "SELECT COALESCE(SUM(balance),0) FROM safes WHERE safe_type = 'bank'"),
            bank);
      });
    }

    test('endorsed ← cancelled مرفوض (برمز الإلغاء للمستلمة) بلا أثر', () async {
      final id = await endorsedPaper(300);
      final gids = await jeGids(id);
      await expectLater(
          go(id, 'cancelled'), throwsA(isA<ChequeCancelNotAllowedException>()));
      expect((await db.getCommercialPaper(id))!.status, 'endorsed');
      expect(await jeGids(id), gids);
    });

    test('endorsed ← bounced مرفوض بلا أثر حتى CH-1 (لا يعود دين المورد)',
        () async {
      final id = await endorsedPaper(300);
      final gids = await jeGids(id);
      await expectLater(go(id, 'bounced'), throwsStateError);
      expect((await db.getCommercialPaper(id))!.status, 'endorsed');
      expect(await jeGids(id), gids);
    });

    test('الصادرة لا تتأثر: issued ← cashed/collected ما زالت مسموحة', () async {
      final id = await newPaper(410, direction: 'issued', no: 'ISS-1');
      await go(id, 'cashed');
      expect((await db.getCommercialPaper(id))!.status, 'cashed');
    });
  });

  // ══════════════════════════════════════════════════════════════════════
  // (ج) «مرتد ← حافظة»
  // ══════════════════════════════════════════════════════════════════════
  // رد المحاسب 29-11 س-ج2: إعادة الشيك المرتد إلى الصندوق «مع القيد المناسب».
  // الكود: `bounced` في خريطة الانتقالات = {deposited, deposited_for_collection,
  // returned, cancelled}؛ فالانتقال إلى in_portfolio **مرفوض أصلاً في الـDAO**
  // (الزر في الواجهة كان يفشل)، فلا قيد ناقص ولا ذمة معلّقة.
  group('ج مرتد ← حافظة', () {
    test('bounced ← in_portfolio يُرفض في الـDAO بلا أي أثر (ذمة العميل تبقى 0)',
        () async {
      final id = await newPaper(500);
      await go(id, 'deposited');
      await go(id, 'bounced');
      expect(await partyBalance(customerId), closeTo(0, 0.001));
      final gids = await jeGids(id);
      final hist = (await db.getPaperHistory(id)).length;

      await expectLater(go(id, 'in_portfolio'), throwsA(isA<StateError>()));

      expect((await db.getCommercialPaper(id))!.status, 'bounced');
      expect(await partyBalance(customerId), closeTo(0, 0.001));
      expect(await partyLedger(customerId), closeTo(0, 0.001));
      expect(await notesReceivable(), closeTo(0, 0.001));
      expect(await jeGids(id), gids);
      expect((await db.getPaperHistory(id)).length, hist);
    });

    test('إعادة الإيداع المباشرة bounced ← deposited تبقى كما هي (قيد + ذمة −500)',
        () async {
      final id = await newPaper(500);
      await go(id, 'deposited');
      await go(id, 'bounced');
      await go(id, 'deposited');
      expect(await partyBalance(customerId), closeTo(-500, 0.001));
      expect(await partyLedger(customerId), closeTo(-500, 0.001));
      expect(await notesReceivable(), closeTo(500, 0.001));
    });
  });

  // ══════════════════════════════════════════════════════════════════════
  // (د) reissueToParty
  // ══════════════════════════════════════════════════════════════════════
  // رد المحاسب 28-11 م10: «التظهير: مدين المورد». كان `reissueToParty` يمرّر
  // نسخة الورقة المقروءة قبل كتابة endorsedToPartyId فيقع القيد على حساب العميل
  // الأصلي (عيب FA-34 الذي أُصلح في changePaperStatus ولم يُصلَح هنا).
  group('د reissueToParty يقيّد التظهير على المورد المظهَّر له', () {
    test('إعادة الإصدار من الحافظة: مدين حساب المورد 300 / دائن أوراق القبض، '
        'وحساب العميل الأصلي لا يتحرك بالتظهير', () async {
      final id = await newPaper(300);
      await go(id, 'in_portfolio');
      // بعد الاستلام: العميل دائن 300 (−300) وأوراق القبض مدينة 300.
      expect(await partyLedger(customerId), closeTo(-300, 0.001));
      expect(await notesReceivable(), closeTo(300, 0.001));

      await db.reissueToParty(paperId: id, newPartyId: supplierId, changedBy: 1);

      expect((await db.getCommercialPaper(id))!.status, 'endorsed');
      expect((await db.getCommercialPaper(id))!.endorsedToPartyId, supplierId);
      expect(await partyLedger(supplierId), closeTo(300, 0.001),
          reason: 'أستاذ المورد مدين بالمبلغ');
      expect(await partyLedger(customerId), closeTo(-300, 0.001),
          reason: 'العميل الأصلي لا يُدان بالتظهير: يبقى −300');
      final ls = await linesOfPaper(id, 'endorsed');
      final supAcc = await partyAccountId(supplierId);
      final nrAcc = (await db.getAccountByCode('1123'))!.id;
      expect(ls, hasLength(2));
      expect(ls.singleWhere((l) => l.accountId == supAcc).debit, 300,
          reason: 'مدين: المورد المظهَّر له (لا العميل الأصلي)');
      expect(ls.singleWhere((l) => l.accountId == nrAcc).credit, 300,
          reason: 'دائن: أوراق القبض (حساب القيد كما في changePaperStatus)');
      expect(await notesReceivable(), closeTo(0, 0.001));
    });

    test('نفس نتيجة changePaperStatus(endorsed, endorsedToPartyId) تماماً', () async {
      final a = await newPaper(300, no: 'A-1');
      final b = await newPaper(300, no: 'B-1');
      await db.reissueToParty(paperId: a, newPartyId: supplierId, changedBy: 1);
      await db.changePaperStatus(
          paperId: b,
          newStatus: 'endorsed',
          changedBy: 1,
          endorsedToPartyId: supplierId);
      final la = await linesOfPaper(a, 'endorsed');
      final lb = await linesOfPaper(b, 'endorsed');
      expect([for (final l in la) (l.accountId, l.debit, l.credit)]..sort((x, y) => x.$1.compareTo(y.$1)),
          [for (final l in lb) (l.accountId, l.debit, l.credit)]..sort((x, y) => x.$1.compareTo(y.$1)));
      // parties.balance: م-ح-50 (ج2-04) — التجيير يحرّك بطاقة المُجيَّر إليه
      // بنفس اتجاه مدين القيد (مورد: −300 لكل ورقة، ورقتان هنا) = حسابه الفرعي.
      expect(await partyBalance(supplierId), closeTo(-600, 0.001));
    });
  });

  // ══════════════════════════════════════════════════════════════════════
  // (أ) حراسة الواجهة والمضيف والمعترض وإعادة التشغيل (فحص مصدر)
  // ══════════════════════════════════════════════════════════════════════
  group('أ حراسة إلغاء المستلمة خارج الـDAO', () {
    String read(String p) => File(p).readAsStringSync();

    test('الشاشة القديمة: زر «إلغاء» للصادرة وحدها، ولا زر «حافظة» من المرتد', () {
      final src = read('lib/presentation/screens/commercial_papers_screen.dart');
      final lines = src.split('\n');
      final i = lines.indexWhere((l) =>
          l.contains("changeStatus(repo, paper.id, 'cancelled')"));
      expect(i, greaterThan(0), reason: 'زر الإلغاء للصادرة يبقى');
      final ctx = lines.sublist(i - 3, i + 1).join('\n');
      expect(ctx, contains('isIssued'),
          reason: 'الزر مشروط بالصادرة فقط (رد المحاسب 29-11 س-ج3)');
      final b = src.indexOf("status == 'bounced'");
      final bounced = src.substring(b, src.indexOf('// Always show print'));
      expect(bounced.contains("'in_portfolio'"), isFalse,
          reason: 'زر «حافظة» من المرتد مخفي حتى CH-1 (v4§8-ج)');
      // المرشّح والتسمية للقراءة يبقيان.
      expect(src, contains("PopupMenuItem(value: 'cancelled'"));
    });

    test('المضيف: putCommercialPaperStatus يردّ 409 cheque_cancel_not_allowed', () {
      final src =
          read('lib/services/api/data/api_data_commercial_papers.dart');
      expect(src, contains('ChequeCancelNotAllowedException'));
      expect(src, contains("statusCode: 409"));
    });

    test('المعترض: update_status يرفض محلياً قبل الصف في الصندوق الصادر', () {
      final src = read('lib/services/interceptor/cwi_trading_papers.dart');
      final u = src.indexOf('static Future<bool> updateCommercialPaperStatus');
      final q = src.indexOf('_tryOrQueueVoid', u);
      final guard = src.indexOf('ChequeCancelNotAllowedException', u);
      expect(guard, greaterThan(u));
      expect(guard, lessThan(q), reason: 'الرفض قبل _tryOrQueueVoid');
    });

    test('العميل: الرفض 409 نهائي (dead-letter) لا يُطوى إلى نجاح ولا يُعاد', () {
      // نصّ الاستثناء كما يصل من الخادم (409 بالرمز) يُصنَّف رفضاً نهائياً.
      expect(isTerminalBusinessConflict('Exception: Server error (409): {"code":"$kChequeCancelNotAllowedCode"}'), isTrue);
      expect(isTerminalBusinessConflict('409 Conflict: already exists'), isFalse);
    });
  });
}
