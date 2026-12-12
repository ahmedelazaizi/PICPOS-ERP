// موجة الاسترداد (د) — سند صرف بفئة `customer_refund` على مستوى الـDAO (م7/م11/م12).
//
// المقيس بأرقام ثلاث خانات (JOD): القيد (مدين حساب العميل / دائن الخزنة)، زيادة
// رصيد العميل مرّةً واحدة، ظهوره في الكشف، السببُ في `field_audit_logs`، السقفُ =
// الدائن − غير المحصَّل (بحدّ أدنى صفر) على مستوى الشركة، **لا استثناء حتى لمدير
// النظام**، العملةُ الأساسيةُ فقط، لا سندَ شيك، والفئاتُ الأخرى لا تتغيّر.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/customer_refund_service.dart';

import '../helpers/empty_role.dart';
import '../scenarios/scenario_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ScenarioWorld w;
  late AppDatabase db;

  setUp(() async {
    w = await ScenarioWorld.create();
    db = w.db;
    await w.grant(PermissionCodes.customerRefund);
  });
  tearDown(() async => w.dispose());

  /// عميلٌ رصيدُه الدائن [credit] (بإشارة `parties.balance` سالبة) وعليه شيكاتٌ
  /// واردةٌ بالحالات المعطاة.
  Future<int> customer(double credit,
      {List<(double, String)> cheques = const [], String name = 'عميل'}) async {
    final id = await w.addCustomer(name);
    if (credit != 0) await db.adjustPartyBalance(id, -credit);
    var n = 0;
    for (final (amount, status) in cheques) {
      await db.into(db.commercialPapers).insert(CommercialPapersCompanion.insert(
            paperNumber: '$name-${n++}',
            type: 'cheque',
            direction: 'received',
            partyId: id,
            amount: amount,
            issueDate: DateTime(2026, 8, 1),
            dueDate: DateTime(2026, 9, 1),
            status: Value(status),
          ));
    }
    return id;
  }

  Future<int> refund(int partyId, double amount,
          {String? reason = 'استرداد عربون', int? user, double discount = 0,
          int? currencyId, double? foreignAmount, bool cheque = false}) =>
      db.createPaymentVoucher(
        amount: amount,
        category: kCustomerRefundCategory,
        partyId: partyId,
        safeId: w.cashSafeId,
        userId: user ?? w.userId,
        reason: reason,
        discount: discount,
        currencyId: currencyId,
        foreignAmount: foreignAmount,
        skipSafeTransaction: cheque,
        skipJournalEntry: cheque,
      );

  Future<double> balanceOf(int id) async => (await db.getPartyById(id))!.balance;

  Future<List<num>> snap(int partyId) async {
    Future<int> count(String t) async =>
        (await db.customSelect('select count(*) c from $t').getSingle())
            .data['c'] as int;
    return [
      await count('journal_entries'),
      await count('safe_transactions'),
      await count('field_audit_logs'),
      await balanceOf(partyId),
      await w.safeBalance(),
    ];
  }

  Matcher rejectedWith(String code, [List<String> parts = const []]) =>
      throwsA(predicate((e) =>
          e is CustomerRefundException &&
          e.code == code &&
          parts.every(e.message.contains)));

  group('(١) السند: القيد والرصيد والكشف والسبب', () {
    test('عميل دائن ١٠٠٠ منها شيك غير محصَّل ٤٠٠: استرداد ٦٠٠ يمرّ مرّةً واحدة', () async {
      final c = await customer(1000, cheques: [(400, 'pending')]);
      final safeBefore = await w.safeBalance();

      final id = await refund(c, 600);

      // رصيد العميل: −١٠٠٠ → −٤٠٠ (يزيد ٦٠٠ مرّةً واحدة، لا ١٢٠٠).
      expect(await balanceOf(c), closeTo(-400.000, 0.0005));
      expect(await w.safeBalance(), closeTo(safeBefore - 600.000, 0.0005));
      final row = await (db.select(db.safeTransactions)
            ..where((t) => t.id.equals(id)))
          .getSingle();
      expect(row.category, 'customer_refund');
      expect(row.transactionType, 'payment');
      expect(row.partyId, c);
      expect(row.amount, closeTo(600.000, 0.0005));

      // القيد: مدين حساب العميل الفرعي ٦٠٠ / دائن الخزنة ٦٠٠ (قيدٌ واحد متوازن).
      final je = await (db.select(db.journalEntries)
            ..where((e) =>
                e.referenceType.equals('payment_voucher') &
                e.referenceId.equals(id)))
          .getSingle();
      final lines = await (db.select(db.journalEntryLines)
            ..where((l) => l.entryId.equals(je.id)))
          .get();
      final party = (await db.getPartyById(c))!;
      final safe = (await db.getSafeById(w.cashSafeId))!;
      final cashAcc =
          safe.linkedAccountId ?? (await db.getAccountByCode('1111'))!.id;
      expect(lines, hasLength(2));
      expect(lines.singleWhere((l) => l.accountId == party.accountId).debit,
          closeTo(600.000, 0.0005));
      expect(lines.singleWhere((l) => l.accountId == cashAcc).credit,
          closeTo(600.000, 0.0005));
      expect(lines.fold<double>(0, (s, l) => s + l.debit),
          closeTo(lines.fold<double>(0, (s, l) => s + l.credit), 0.0005));

      // يظهر في كشف الحساب مديناً ٦٠٠ (الرصيد الافتتاحيّ −١٠٠٠ هنا بتعديلٍ
      // مباشر لا مستند، فالكشف يضمّ الشيك −٤٠٠ والاسترداد +٦٠٠ = ٢٠٠).
      final statement = await db.getPartyStatement(c);
      expect(statement.singleWhere((e) => e.entryType == 'payment').debit,
          closeTo(600.000, 0.0005));
      expect(statement.last.balance, closeTo(200.000, 0.0005));

      // السبب والمبلغ والمتاح لحظة الصرف في field_audit_logs.
      final logs = await (db.select(db.fieldAuditLogs)
            ..where((l) =>
                l.entityType.equals('customer_refund') & l.entityId.equals(id)))
          .get();
      expect(logs.map((l) => l.fieldKey),
          containsAll(['reason', 'amount', 'party_id']));
      expect(logs.every((l) => l.changeReason == 'استرداد عربون'), isTrue);
      expect(logs.every((l) => l.changedBy == w.userId), isTrue);
      final amountLog = logs.singleWhere((l) => l.fieldKey == 'amount');
      expect(amountLog.oldValue, '600.000', reason: 'المتاح لحظة الصرف');
      expect(amountLog.newValue, '600.000');
      expect(await w.unbalancedEntries(), isEmpty);
    });
  });

  group('(٢-ج/د) السقف = الدائن − غير المحصَّل على مستوى الشركة', () {
    test('٧٠٠ مرفوض (السقف ٦٠٠) برسالة تذكر السقف والمطلوب ولا يتغيّر شيء', () async {
      final c = await customer(1000, cheques: [(400, 'pending')]);
      final before = await snap(c);
      await expectLater(
          refund(c, 700),
          rejectedWith('refund_exceeds_available',
              ['600.000', '700.000', '400.000', '1000.000']));
      expect(await snap(c), before);
    });

    test('حدّ المليم: ٦٠٠٫٠٠١ مرفوض و٦٠٠٫٠٠٠ يمرّ', () async {
      final c = await customer(1000, cheques: [(400, 'in_portfolio')]);
      await expectLater(refund(c, 600.001), rejectedWith('refund_exceeds_available'));
      await refund(c, 600.000);
      expect(await balanceOf(c), closeTo(-400.000, 0.0005));
      // وبعده السقف صفر: الدائن ٤٠٠ كلُّه مقابل شيكٍ غير محصَّل.
      await expectLater(refund(c, 0.001),
          rejectedWith('refund_exceeds_available', ['0.000']));
    });

    test('الشيك المظهَّر غير محصَّل أيضاً: دائن ١٠٠٠ وشيك مظهَّر ٤٠٠ ⇒ السقف ٦٠٠', () async {
      final c = await customer(1000, cheques: [(400, 'endorsed')]);
      await expectLater(refund(c, 700), rejectedWith('refund_exceeds_available', ['600.000']));
      await refund(c, 600);
      expect(await balanceOf(c), closeTo(-400.000, 0.0005));
    });

    test('الإيداع والتحصيل: كلُّ الحالات غير المحصَّلة تُطرح، والمحصَّل والمرتدّ لا', () async {
      final c = await customer(1000, cheques: [
        (100, 'pending'),
        (100, 'deposited'),
        (100, 'deposited_for_collection'),
        (100, 'cashed'), // محصَّل: لا يُطرح
        (100, 'bounced'), // مرتدّ: لا يُطرح
        (100, 'cancelled'), // ملغى: لا يُطرح
      ]);
      await expectLater(refund(c, 700.001), rejectedWith('refund_exceeds_available', ['700.000']));
      await refund(c, 700);
    });

    test('شيكات العميل الصادرة/المحذوفة لا تُحسب (الوارد غير المحذوف فقط)', () async {
      final c = await customer(1000, cheques: [(400, 'pending')]);
      await (db.update(db.commercialPapers)
            ..where((p) => p.partyId.equals(c)))
          .write(CommercialPapersCompanion(deletedAt: Value(DateTime(2026, 9, 1))));
      await refund(c, 1000); // المحذوفة لا تحجز
      expect(await balanceOf(c), closeTo(0.000, 0.0005));
    });

    test('طرف بلا رصيد دائن: مدين ٣٠٠ ⇒ السقف صفر', () async {
      final c = await customer(-300); // balance +300
      expect(await balanceOf(c), closeTo(300.000, 0.0005));
      final before = await snap(c);
      await expectLater(refund(c, 0.001),
          rejectedWith('refund_exceeds_available', ['0.000', '0.001']));
      await expectLater(refund(c, 100), rejectedWith('refund_exceeds_available'));
      expect(await snap(c), before);
    });

    test('طرف رصيده صفر ⇒ السقف صفر', () async {
      final c = await customer(0);
      await expectLater(refund(c, 1), rejectedWith('refund_exceeds_available', ['0.000']));
    });

    test('دائن ٣٠٠ وغير محصَّل ٤٠٠ ⇒ السقف صفر (بحدّ أدنى صفر لا سالب)', () async {
      final c = await customer(300, cheques: [(400, 'pending')]);
      await expectLater(refund(c, 0.001), rejectedWith('refund_exceeds_available', ['0.000']));
    });

    test('مدير النظام لا يتجاوز السقف (م12: حتى بموافقة المدير)', () async {
      final adminRole = await db.into(db.roles).insert(RolesCompanion.insert(
          name: 'مدير النظام', isSystemRole: const Value(true)));
      final admin = await db.createUser(
          username: 'sys_admin',
          password: 'admin-pw-1',
          displayName: 'مدير',
          roleId: adminRole);
      // P-1/6: `customer_refund` حرجةٌ فلا يملكها مدير النظام ضمناً؛ يُمنح هنا صراحةً.
      final refundPerm = await (db.select(db.permissions)
            ..where((p) => p.code.equals(PermissionCodes.customerRefund)))
          .getSingle();
      await db.addPermissionToRole(adminRole, refundPerm.id);
      final c = await customer(1000, cheques: [(400, 'pending')]);
      final before = await snap(c);
      await expectLater(refund(c, 700, user: admin),
          rejectedWith('refund_exceeds_available', ['600.000', '700.000']));
      expect(await snap(c), before);
      await refund(c, 600, user: admin); // وفي حدّ السقف يمرّ
    });
  });

  group('(٢-أ/ب) الصلاحية والسبب', () {
    test('بلا صلاحية customer_refund ⇒ مرفوض ولا يتغيّر شيء', () async {
      final u = await db.createUser(
          username: 'plain', password: 'plain-pw-1', displayName: 'عادي', roleId: await emptyRoleId(db));
      final c = await customer(1000);
      final before = await snap(c);
      await expectLater(refund(c, 100, user: u), throwsA(isA<PermissionDeniedException>()));
      expect(await snap(c), before);
    });

    test('بلا مستخدم (userId فارغ) ⇒ مرفوض (لا موافقة بديلة ولا مسار نظام)', () async {
      final c = await customer(1000);
      await expectLater(
          db.createPaymentVoucher(
              amount: 100,
              category: kCustomerRefundCategory,
              partyId: c,
              safeId: w.cashSafeId,
              reason: 'x'),
          throwsA(isA<PermissionDeniedException>()));
    });

    test('السبب إلزامي: null أو فراغ ⇒ مرفوض', () async {
      final c = await customer(1000);
      final before = await snap(c);
      await expectLater(refund(c, 100, reason: null), rejectedWith('refund_reason_required'));
      await expectLater(refund(c, 100, reason: '   '), rejectedWith('refund_reason_required'));
      expect(await snap(c), before);
    });

    test('مبلغ ≤ ٠ مرفوض', () async {
      final c = await customer(1000);
      await expectLater(refund(c, 0), rejectedWith('refund_amount_invalid'));
      await expectLater(refund(c, -50), rejectedWith('refund_amount_invalid'));
      expect(await balanceOf(c), closeTo(-1000.000, 0.0005));
    });
  });

  group('(٢-ج) العملة الأساسية فقط، لا شيك، لا خصم، عميلٌ خالص', () {
    test('عملة أجنبية مرفوضة', () async {
      final usd = await db.into(db.currencies).insertReturning(
          CurrenciesCompanion.insert(
              code: 'USD', name: 'US Dollar', symbol: r'$', exchangeRate: const Value(2.000)));
      final c = await customer(1000);
      final before = await snap(c);
      await expectLater(refund(c, 100, currencyId: usd.id, foreignAmount: 50),
          rejectedWith('refund_base_currency_only'));
      await expectLater(refund(c, 100, currencyId: usd.id),
          rejectedWith('refund_base_currency_only'));
      expect(await snap(c), before);
    });

    test('لا صرف بشيك ولا خصم', () async {
      final c = await customer(1000);
      final before = await snap(c);
      await expectLater(refund(c, 100, cheque: true), rejectedWith('refund_no_cheque'));
      await expectLater(refund(c, 100, discount: 5), rejectedWith('refund_no_discount'));
      expect(await snap(c), before);
    });

    test('المورد والجهة المزدوجة مرفوضان', () async {
      final s = await w.addSupplier('مورد');
      await db.adjustPartyBalance(s, -500);
      await expectLater(refund(s, 100), rejectedWith('refund_customer_only'));
      final dual = await customer(1000, name: 'مزدوج');
      await (db.update(db.parties)..where((p) => p.id.equals(dual)))
          .write(const PartiesCompanion(isSupplier: Value(true)));
      await expectLater(refund(dual, 100), rejectedWith('refund_customer_only'));
    });

    test('بلا طرف مرفوض', () async {
      await expectLater(
          db.createPaymentVoucher(
              amount: 10,
              category: kCustomerRefundCategory,
              safeId: w.cashSafeId,
              userId: w.userId,
              reason: 'x'),
          rejectedWith('refund_party_required'));
    });
  });

  group('م7: لا حذف لسند الاسترداد (يُعكس بقيدٍ مرتبط)', () {
    test('deleteExpenseTransaction يرفض ولا يمسّ الخزنة ولا القيد ولا رصيد العميل',
        () async {
      final c = await customer(1000, cheques: [(400, 'pending')]);
      final id = await refund(c, 600);
      final before = await snap(c);
      await expectLater(db.deleteExpenseTransaction(id),
          throwsA(isA<StateError>().having((e) => e.message, 'message', contains('لا يُحذف'))));
      expect(await snap(c), before);
      final row = await (db.select(db.safeTransactions)
            ..where((t) => t.id.equals(id)))
          .getSingle();
      expect(row.deletedAt, isNull);
    });
  });

  group('(٥) الفئات الأخرى لا تتغيّر', () {
    test('سند صرف عميل بفئة قديمة بلا صلاحية ولا سبب ولا سقف يمرّ كما كان', () async {
      final u = await db.createUser(
          username: 'plain2', password: 'plain-pw-2', displayName: 'عادي', roleId: await emptyRoleId(db));
      final c = await customer(300);
      // أكبر من الدائن (يعبر السقف): السلوك القديم لفئة «customers» لم يتغيّر.
      await db.createPaymentVoucher(
          amount: 800,
          category: 'customers',
          partyId: c,
          safeId: w.cashSafeId,
          userId: u);
      expect(await balanceOf(c), closeTo(500.000, 0.0005));
    });
  });

  group('دالة المتاح على مستوى الشركة', () {
    test('customerRefundBreakdown: دائن ١٠٠٠٫٥٠٠ وغير محصَّل ٤٠٠٫٢٥٠ ⇒ ٦٠٠٫٢٥٠', () async {
      final c = await customer(1000.5, cheques: [(400.25, 'pending')]);
      final b = await db.customerRefundBreakdown(c);
      expect(b.credit, closeTo(1000.500, 0.0005));
      expect(b.uncollected, closeTo(400.250, 0.0005));
      expect(b.availableForRefund, closeTo(600.250, 0.0005));
      expect(b.availableForUse, closeTo(1000.500, 0.0005));
    });
  });
}
