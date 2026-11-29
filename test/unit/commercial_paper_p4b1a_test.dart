// P4-ب1أ — ثلاثة عيوب مالية في الأوراق التجارية المستلمة (شيكات القبض).
//
// المرجع: .agents/qa/p4_balances_cheques_analysis.md §2-(د) د-1/د-2/د-3.
//   1. إلغاء ورقة مستلمة (pending/in_portfolio/deposited/deposited_for_collection)
//      يعكس أثر الاستلام: مدين العميل / دائن أوراق القبض + adjustPartyBalance(+).
//   2. إعادة إيداع المرتد (bounced→deposited) تعيد أثر الاستلام (مدين أوراق القبض /
//      دائن العميل، adjustPartyBalance(−)) بفعل مرقَّم بالدورة (redeposit_<n>)،
//      وتصير أفعال التحصيل/الارتداد اللاحقة مرقَّمة بالدورة (<verb>_c<k>).
//   3. التحصيل الجزئي معطَّل مؤقتاً (قرار المالك 2026-11-27).
//
// كل اختبار يقارن ثلاثة أرقام يجب أن تتفق: parties.balance = ختامي كشف الحساب
// = رصيد أستاذ حساب العميل الفرعي. وأرقام ثلاث خانات (500 / 250 …) لا تتطابق
// صدفةً مع أي رقم آخر.

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/journal_entry_gid.dart';
import 'package:picpos_erp/data/database/database.dart';

void main() {
  late AppDatabase db;
  late int customerId;
  late int supplierId;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    // الفاعل المطلوب (FK) والخزائن الافتراضية (نقد/بنك) يبذرها forTesting.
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
        name: 'عميل P4ب1أ', isCustomer: const Value(true)));
    supplierId = await db.insertParty(PartiesCompanion.insert(
        name: 'مورد P4ب1أ', isCustomer: const Value(false), isSupplier: const Value(true)));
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

  Future<double> notesReceivable() async =>
      ledger((await db.getAccountByCode('1123'))!.id);

  Future<double> safesOf(String type) =>
      sum('SELECT COALESCE(SUM(balance),0) FROM safes WHERE safe_type = ?', [type]);

  Future<double> statementClosing(int pid) async {
    final s = await db.getPartyStatement(pid);
    return s.isEmpty ? 0 : s.last.balance;
  }

  /// parties.balance = ختامي الكشف = أستاذ العميل — الثلاثة معاً.
  Future<void> expectThreeAgree(int pid, double expected, String when) async {
    expect(await partyBalance(pid), closeTo(expected, 0.001),
        reason: '$when: parties.balance');
    expect(await statementClosing(pid), closeTo(expected, 0.001),
        reason: '$when: ختامي كشف الحساب');
    expect(await ledger(await partyAccountId(pid)), closeTo(expected, 0.001),
        reason: '$when: رصيد أستاذ العميل');
  }

  Future<void> expectBooksBalanced() async {
    final d = await sum('SELECT COALESCE(SUM(l.debit),0) FROM journal_entry_lines l '
        'JOIN journal_entries e ON e.id = l.entry_id WHERE e.is_deleted = 0');
    final c = await sum('SELECT COALESCE(SUM(l.credit),0) FROM journal_entry_lines l '
        'JOIN journal_entries e ON e.id = l.entry_id WHERE e.is_deleted = 0');
    expect(d, closeTo(c, 0.001), reason: 'الأستاذ متزن');
  }

  Future<int> newPaper(double amount,
      {String direction = 'received', int? partyId, String no = 'CHQ-P4'}) {
    return db.createCommercialPaper(
      paperNumber: no,
      type: 'cheque',
      direction: direction,
      partyId: partyId ?? (direction == 'received' ? customerId : supplierId),
      amount: amount,
      issueDate: DateTime(2026, 11, 1),
      dueDate: DateTime(2026, 12, 1),
    );
  }

  Future<void> go(int paperId, String status) => db.changePaperStatus(
      paperId: paperId, newStatus: status, changedBy: 1);

  Future<String> gidOf(int paperId) async =>
      (await db.getCommercialPaper(paperId))!.globalId!;

  Future<List<String>> jeGids(int paperId) async {
    final rows = await (db.select(db.journalEntries)
          ..where((e) =>
              e.referenceType.equals('commercial_paper') &
              e.referenceId.equals(paperId) &
              e.isDeleted.equals(false)))
        .get();
    return [for (final r in rows) r.globalId ?? ''];
  }

  String gid(String paperGid, String verb) => JournalEntryGid.compute(
      sourceType: JournalEntryGid.sourceCommercialPaper,
      sourceGid: paperGid,
      verb: verb);

  Future<List<({double debit, double credit, int accountId})>> linesOf(
      String jeGid) async {
    final je = await (db.select(db.journalEntries)
          ..where((e) => e.globalId.equals(jeGid)))
        .getSingleOrNull();
    if (je == null) return [];
    final ls = await (db.select(db.journalEntryLines)
          ..where((l) => l.entryId.equals(je.id)))
        .get();
    return [for (final l in ls) (debit: l.debit, credit: l.credit, accountId: l.accountId)];
  }

  // ══════════════════════════════════════════════════════════════════════
  // د-1: لا إلغاء لشيك مستلم — قُلبت المجموعة بقرار المحاسب (P-0 §8-أ)
  // ══════════════════════════════════════════════════════════════════════
  // رد المحاسب 29-11 (D:\qa\replies_29_11\summary.txt) بند س-ج3: «لا يوجد إلغاء
  // شيك مطلقاً؛ خطأ الإدخال بعكس المستند حسب الصلاحية»، وردّ 28-11 (accountant_reply.txt)
  // م1: «الإجراء هو سحب الشيك لا إلغاؤه». كانت هذه المجموعة تثبت أن الإلغاء يعكس
  // القيد والرصيد (ب-1أ د-1)؛ صارت تثبت أن `cancelled` للمستلمة **يُرفض بلا أي أثر**
  // (لا قيد ولا رصيد ولا حالة ولا سطر تاريخ). الاختبارات الستة كلها باقية بأسمائها
  // الجديدة ولم يُحذف منها شيء؛ واختبار الصادرة (آخر المجموعة) كما هو: سؤال ج-1 مفتوح.
  group('د-1 لا إلغاء لشيك مستلم (رد المحاسب 29-11 س-ج3)', () {
    /// يلتقط كل ما يمكن أن يمسّه الإلغاء ثم يطلبه ويثبت الرفض بالرمز ولا أثر.
    Future<void> expectRejectedWithoutTrace(int id, String when) async {
      final status0 = (await db.getCommercialPaper(id))!.status;
      final bal0 = await partyBalance(customerId);
      final gids0 = await jeGids(id);
      final hist0 = (await db.getPaperHistory(id)).length;
      final nr0 = await notesReceivable();
      final bank0 = await safesOf('bank');
      final cash0 = await safesOf('cash');

      await expectLater(
          go(id, 'cancelled'),
          throwsA(isA<ChequeCancelNotAllowedException>().having(
              (e) => e.toString(), 'الرسالة', contains('لا يوجد إلغاء'))),
          reason: '$when: الإلغاء للمستلمة يُرفض برمز cheque_cancel_not_allowed');

      expect((await db.getCommercialPaper(id))!.status, status0,
          reason: '$when: الحالة لم تتغير');
      expect(await partyBalance(customerId), closeTo(bal0, 0.001),
          reason: '$when: parties.balance لم يتحرك');
      expect(await jeGids(id), gids0, reason: '$when: لا قيد جديد');
      expect((await db.getPaperHistory(id)).length, hist0,
          reason: '$when: لا سطر تاريخ');
      expect(await notesReceivable(), closeTo(nr0, 0.001),
          reason: '$when: أوراق القبض كما هي');
      expect(await safesOf('bank'), bank0, reason: '$when: خزنة البنك');
      expect(await safesOf('cash'), cash0, reason: '$when: خزنة النقد');
    }

    test('من pending: يُرفض الإلغاء بلا قيد ولا رصيد، والكشف = الرصيد = الأستاذ', () async {
      final id = await newPaper(400);
      await expectThreeAgree(customerId, -400, 'قبل محاولة الإلغاء');
      expect(await notesReceivable(), closeTo(400, 0.001));

      await expectRejectedWithoutTrace(id, 'من pending');

      await expectThreeAgree(customerId, -400, 'بعد الرفض');
      expect(await notesReceivable(), closeTo(400, 0.001),
          reason: 'الشيك ما زال مستلَماً: أوراق القبض مدينة بـ400');
      expect(await jeGids(id), hasLength(1), reason: 'قيد الاستلام وحده');
      await expectBooksBalanced();
    });

    for (final from in ['in_portfolio', 'deposited', 'deposited_for_collection']) {
      test('من $from: يُرفض الإلغاء ولا حركة خزنة ولا قيد', () async {
        final id = await newPaper(250);
        await go(id, from);
        await expectThreeAgree(customerId, -250, 'قبل محاولة الإلغاء من $from');

        await expectRejectedWithoutTrace(id, 'من $from');

        await expectThreeAgree(customerId, -250, 'بعد الرفض من $from');
        expect(await notesReceivable(), closeTo(250, 0.001));
        expect(await jeGids(id), hasLength(1),
            reason: 'قيد استلام فقط (لا قيد وسيط للإيداع ولا قيد إلغاء)');
        await expectBooksBalanced();
      });
    }

    test('تكرار الطلب يُرفض في كل مرة ولا يترك أثراً (كان: «الأثر مرة واحدة»)', () async {
      final id = await newPaper(400);
      await expectRejectedWithoutTrace(id, 'المحاولة 1');
      await expectRejectedWithoutTrace(id, 'المحاولة 2');
      await expectThreeAgree(customerId, -400, 'بعد محاولتين');
      expect((await jeGids(id)).where((g) => g.endsWith('-cancelled')), isEmpty);
    });

    test('الرفض يسبق أي كتابة: حتى مع حقن فشل في parties يُرمى رفض الإلغاء نفسه '
        '(كان: «فشل أثر الرصيد يتراجع بالانتقال كله»)', () async {
      final id = await newPaper(400);
      await db.customStatement('CREATE TRIGGER p4_fail_party BEFORE UPDATE ON '
          "parties BEGIN SELECT RAISE(ABORT, 'p4 injected failure'); END");
      try {
        // لو وصل الطلب إلى الكتابة لفشل بالحقن (SqliteException) لا برفض الإلغاء.
        await expectLater(go(id, 'cancelled'),
            throwsA(isA<ChequeCancelNotAllowedException>()));
      } finally {
        await db.customStatement('DROP TRIGGER p4_fail_party');
      }
      expect((await db.getCommercialPaper(id))!.status, 'pending');
      expect(await partyBalance(customerId), closeTo(-400, 0.001));
      expect((await jeGids(id)).where((g) => g.endsWith('-cancelled')), isEmpty);
      expect((await db.getPaperHistory(id)).any((h) => h.toStatus == 'cancelled'),
          isFalse);
    });

    test('الإلغاء من endorsed يُرفض برمز الإلغاء (كان: «لا يُمَسّ ب-1ب»): '
        'لا قيد ولا رصيد', () async {
      final id = await newPaper(300);
      await db.changePaperStatus(
          paperId: id,
          newStatus: 'endorsed',
          changedBy: 1,
          endorsedToPartyId: supplierId);
      final before = await partyBalance(customerId);
      final gids0 = await jeGids(id);
      await expectLater(
          go(id, 'cancelled'), throwsA(isA<ChequeCancelNotAllowedException>()));
      expect(await partyBalance(customerId), before);
      expect(await jeGids(id), gids0);
      expect((await db.getCommercialPaper(id))!.status, 'endorsed');
    });

    test('من bounced: يُرفض الإلغاء بلا أثر (الخريطة كانت تسمح به)', () async {
      final id = await newPaper(333);
      await go(id, 'deposited');
      await go(id, 'bounced');
      await expectRejectedWithoutTrace(id, 'من bounced');
      await expectThreeAgree(customerId, 0, 'بعد الارتداد والرفض');
    });

    test('ورقة ملغاة قديمة (بيانات سابقة) تبقى مقروءة ويُرفض إلغاؤها ثانيةً بلا أثر',
        () async {
      final id = await newPaper(275);
      // بيانات قديمة: الحالة cancelled مكتوبة مباشرةً كما كانت قبل القرار.
      await db.customStatement(
          "UPDATE commercial_papers SET status = 'cancelled' WHERE id = ?", [id]);
      final gids0 = await jeGids(id);
      final bal0 = await partyBalance(customerId);
      await expectLater(
          go(id, 'cancelled'), throwsA(isA<ChequeCancelNotAllowedException>()));
      expect((await db.getCommercialPaper(id))!.status, 'cancelled');
      expect(await jeGids(id), gids0);
      expect(await partyBalance(customerId), closeTo(bal0, 0.001));
    });

    test('الورقة الصادرة (للمورد) لا تتأثر بالإلغاء', () async {
      final id = await newPaper(350, direction: 'issued');
      final bal = await partyBalance(supplierId);
      final gids = await jeGids(id);
      await go(id, 'cancelled');
      expect(await partyBalance(supplierId), bal);
      expect(await jeGids(id), gids);
    });
  });

  // ══════════════════════════════════════════════════════════════════════
  // د-3: إعادة الإيداع
  // ══════════════════════════════════════════════════════════════════════
  group('د-3 إعادة إيداع المرتد', () {
    test('الحالة أ: استلام→ارتداد→إعادة إيداع→تحصيل', () async {
      final id = await newPaper(500);
      final bank0 = await safesOf('bank');
      await go(id, 'deposited');
      await go(id, 'bounced');
      await expectThreeAgree(customerId, 0, 'بعد الارتداد');
      await go(id, 'deposited');
      await expectThreeAgree(customerId, -500, 'بعد إعادة الإيداع');
      await go(id, 'collected');

      await expectThreeAgree(customerId, -500, 'بعد الدورة');
      expect(await notesReceivable(), closeTo(0, 0.001), reason: 'أوراق القبض = 0');
      expect(await safesOf('bank') - bank0, closeTo(500, 0.001),
          reason: 'البنك زاد بالمبلغ مرة واحدة');
      await expectBooksBalanced();
    });

    test('الحالة ب كما وردت في التحليل (تحصيل ثم ارتداد) غير قابلة للبلوغ: '
        'collected/cashed حالتان نهائيتان في خريطة الانتقالات', () async {
      // التحليل (§2-د-3 الحالة ب) افترض collected→bounced؛ خريطة الانتقالات
      // (commercial_papers_dao.dart:208-217) لا تعرّف مفتاحاً للمصدر collected
      // ولا cashed، فيُرفض الانتقال قبل أي أثر. الاختبار يثبت الرفض وأنه لا أثر.
      for (final terminal in ['collected', 'cashed']) {
        final id = await newPaper(500, no: 'T-$terminal');
        await go(id, 'deposited');
        await go(id, terminal);
        final bal = await partyBalance(customerId);
        final gids = await jeGids(id);
        await expectLater(go(id, 'bounced'), throwsA(isA<StateError>()));
        await expectLater(go(id, 'deposited'), throwsA(isA<StateError>()));
        expect((await db.getCommercialPaper(id))!.status, terminal);
        expect(await partyBalance(customerId), bal);
        expect(await jeGids(id), gids);
      }
    });

    test('الحالة ب المعدَّلة (إيداع بخزنة بنك محدَّدة ثم ارتداد ثم إعادة إيداع '
        'وتحصيل): البنك مرة واحدة والرصيد صحيح', () async {
      final id = await newPaper(500);
      final bank0 = await safesOf('bank');
      final bankSafe = await (db.select(db.safes)
            ..where((s) => s.safeType.equals('bank'))
            ..orderBy([(s) => OrderingTerm.desc(s.isDefault)])
            ..limit(1))
          .getSingle();
      await db.depositForCollection(
          paperId: id, bankSafeId: bankSafe.id, changedBy: 1);
      await go(id, 'bounced');
      expect(await safesOf('bank') - bank0, closeTo(0, 0.001),
          reason: 'ارتداد قبل التحصيل: لا حركة خزنة');
      await expectThreeAgree(customerId, 0, 'بعد الارتداد');
      await go(id, 'deposited_for_collection');
      await expectThreeAgree(customerId, -500, 'بعد إعادة الإيداع');
      await go(id, 'collected');

      await expectThreeAgree(customerId, -500, 'بعد التحصيل');
      expect(await notesReceivable(), closeTo(0, 0.001));
      expect(await safesOf('bank') - bank0, closeTo(500, 0.001),
          reason: 'البنك زاد بالمبلغ مرة واحدة');
      final paperGid = await gidOf(id);
      expect((await linesOf(gid(paperGid, 'collected_c1'))).where((l) => l.debit == 500),
          hasLength(1),
          reason: 'قيد تحصيل الدورة الأولى مرقَّم بالدورة');
      await expectBooksBalanced();
    });
    test('ارتدادان متتاليان بينهما إعادة إيداع: كل ارتداد يُقيَّد مرة', () async {
      final id = await newPaper(500);
      await go(id, 'deposited');
      await go(id, 'bounced');
      await go(id, 'deposited');
      await go(id, 'bounced');
      final paperGid = await gidOf(id);
      final gids = await jeGids(id);
      expect(gids, contains(gid(paperGid, 'bounced')));
      expect(gids, contains(gid(paperGid, 'bounced_c1')),
          reason: 'الارتداد الثاني قيد مستقل (الدورة 1)');
      expect(gids, contains(gid(paperGid, 'redeposit_0')));
      await expectThreeAgree(customerId, 0, 'بعد ارتدادين');
      expect(await notesReceivable(), closeTo(0, 0.001));

      await go(id, 'deposited');
      await go(id, 'collected');
      await expectThreeAgree(customerId, -500, 'بعد إعادة إيداع ثانية وتحصيل');
      expect(await jeGids(id), contains(gid(paperGid, 'redeposit_1')));
      expect(await jeGids(id), contains(gid(paperGid, 'collected_c2')));
      await expectBooksBalanced();
    });

    test('إعادة تشغيل الانتقال نفسه (نفس الدورة) لا تكرر الأثر', () async {
      final id = await newPaper(500);
      await go(id, 'deposited');
      await go(id, 'bounced');
      await go(id, 'deposited');
      await go(id, 'deposited'); // إعادة نفس الانتقال
      await go(id, 'bounced');
      await go(id, 'bounced'); // إعادة نفس الانتقال
      await expectThreeAgree(customerId, 0, 'بعد إعادات التشغيل');
      final redeposits = (await jeGids(id)).where((g) => g.contains('-redeposit_'));
      expect(redeposits, hasLength(1));
      expect(await notesReceivable(), closeTo(0, 0.001));
    });

    test('الدورة الأولى تحتفظ بمعرّفاتها الحالية (توافق البيانات القائمة)', () async {
      final id = await newPaper(500);
      await go(id, 'deposited');
      await go(id, 'collected');
      final paperGid = await gidOf(id);
      expect(await jeGids(id),
          containsAll([gid(paperGid, 'pending'), gid(paperGid, 'collected')]));
    });

    test('كشف الحساب يعرض إعادة الإيداع دائناً', () async {
      final id = await newPaper(500);
      await go(id, 'deposited');
      await go(id, 'bounced');
      await go(id, 'deposited');
      final s = await db.getPartyStatement(customerId);
      final re = s.where((e) => e.description.contains('إعادة إيداع'));
      expect(re, hasLength(1));
      expect(re.single.credit, 500);
      expect(re.single.debit, 0);
    });

    test('الورقة الصادرة: إعادة الإيداع لا قيد ولا رصيد (سلوك قائم)', () async {
      final id = await newPaper(300, direction: 'issued');
      await go(id, 'bounced');
      final bal = await partyBalance(supplierId);
      final gids = await jeGids(id);
      await go(id, 'deposited');
      expect(await partyBalance(supplierId), bal);
      expect(await jeGids(id), gids);
    });
  });

  // ══════════════════════════════════════════════════════════════════════
  // د-2: التحصيل الجزئي محذوف نهائياً (قرار المحاسب 2026-11-28 م3)
  // ══════════════════════════════════════════════════════════════════════
  // كان: «معطَّل» (رفض برسالة عربية). قُلب إلى إثبات **الغياب**: الدالة لم تعد
  // موجودة (NoSuchMethodError) ولا شيء يمسّ الورقة (قرار المحاسب م3: يُحصَّل كاملاً).
  group('د-2 التحصيل الجزئي محذوف (قرار المحاسب 2026-11-28 م3)', () {
    test('لا دالة partialCollection على قاعدة البيانات، ولا تمس الورقة شيئاً', () async {
      final id = await newPaper(900);
      await go(id, 'deposited');
      final jes0 = await jeGids(id);
      final cash0 = await safesOf('cash');
      final hist0 = (await db.getPaperHistory(id)).length;

      expect(
        () => (db as dynamic).partialCollection(
            paperId: id, collectedAmount: 300, changedBy: 1),
        throwsA(isA<NoSuchMethodError>()),
      );

      expect((await db.getCommercialPaper(id))!.amount, 900);
      expect(await jeGids(id), jes0);
      expect(await safesOf('cash'), cash0);
      expect((await db.getPaperHistory(id)).length, hist0);
    });
  });
}
