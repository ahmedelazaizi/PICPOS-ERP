// قرار المالك: إغلاق وردية الكاشير بفرقٍ نقديٍّ لا يُرفض أبداً.
//
// السببُ الجذريّ المقيس: `PosClosingController.handleClosing` كان يعيد `false`
// (ISS-FIN-03) متى كان |الفرق| > ٥× التسامح(١) = ٥ وحداتٍ، ولا يمرّر الحوارُ
// `overrideVariance` فلا سبيلَ للإغلاق. هنا نُغلق بعجزٍ −٣٠٠ من متوقَّع ١٠٠٠
// على قاعدةٍ حقيقيّة ونتحقّق من: الإغلاق، قيد التسوية على الدرج الصحيح،
// واسمَي المُغلِق والمعتمِد في الملاحظة والتدقيق ووصف القيد.
import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_closing_controller.dart';

import '../helpers/shift_drawer_fixture.dart';

class _AdminAuth extends AuthNotifier {
  _AdminAuth(this._state);
  final AuthState _state;

  @override
  AuthState build() => _state;
}

void main() {
  late AppDatabase db;
  late int cashierId;
  late int cashSafeId;
  late AuthState adminAuth;
  late ProviderContainer container;

  setUp(() async {
    db = AppDatabase.forTesting();
    final cashierRole = await db.into(db.roles).insert(
          RolesCompanion.insert(
            name: 'كاشير فرق',
            isSystemRole: const Value(false),
          ),
        );
    cashierId = await db.createUser(
      username: 'variance_cashier',
      password: 'test123',
      displayName: 'الكاشير أحمد',
      roleId: cashierRole,
    );
    var adminRole = await (db.select(db.roles)
          ..where((r) => r.name.equals('مدير النظام')))
        .getSingleOrNull();
    if (adminRole == null) {
      final id = await db.into(db.roles).insert(
            RolesCompanion.insert(
              name: 'مدير النظام',
              isSystemRole: const Value(true),
            ),
          );
      adminRole = await (db.select(db.roles)..where((r) => r.id.equals(id)))
          .getSingle();
    }
    final adminId = await db.createUser(
      username: 'variance_admin',
      password: 'adm1n-Pass-9',
      displayName: 'المدير سامي',
      roleId: adminRole.id,
    );
    final adminUser = await (db.select(db.users)
          ..where((u) => u.id.equals(adminId)))
        .getSingle();
    adminAuth = AuthState(
      isAuthenticated: true,
      userWithRole: UserWithRole(user: adminUser, role: adminRole),
    );
    expect(adminAuth.hasSystemAdminBypass, isTrue,
        reason: 'الاختبارُ يمثّل مديراً يغلق وردية الكاشير');

    cashSafeId = (await db.getDefaultSafeByType('cash'))!.id;
    await db.updateSafeBalance(cashSafeId, 0.0);

    container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      authProvider.overrideWith(() => _AdminAuth(adminAuth)),
    ]);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  /// يفتح وردية الكاشير بمتوقَّع ١٠٠٠ ويحمّل المتحكّم عليها.
  Future<int> openAndLoad() async {
    await giveTill(db, cashierId);
    final shiftId = await db.openShift(cashierId, 1000.0);
    container.listen(posClosingControllerProvider, (_, _) {});
    for (var i = 0; i < 200; i++) {
      if (!container.read(posClosingControllerProvider).isLoading) break;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final s = container.read(posClosingControllerProvider);
    expect(s.isLoading, isFalse);
    expect(s.resolvedShiftId, shiftId);
    expect(s.systemCash, 1000.0);
    return shiftId;
  }

  Future<Shift> shiftRow(int id) =>
      (db.select(db.shifts)..where((s) => s.id.equals(id))).getSingle();

  Future<List<JournalEntryData>> shiftJournals(int shiftId) =>
      (db.select(db.journalEntries)
            ..where((j) =>
                j.referenceType.equals('shift_close') &
                j.referenceId.equals(shiftId)))
          .get();

  test('عجز −٣٠٠ من ١٠٠٠ يُغلَق (لا حجبَ) ويُرحَّل قيدُ العجز على الدرج',
      () async {
    final shiftId = await openAndLoad();
    final ctl = container.read(posClosingControllerProvider.notifier);
    ctl.updateActualCash(700);
    expect(container.read(posClosingControllerProvider).cashVariance, -300);

    final closed = await ctl.handleClosing(printReport: false);

    expect(closed, isTrue,
        reason: 'كان false (ISS-FIN-03) لأن 300 > 5× التسامح');
    final shift = await shiftRow(shiftId);
    expect(shift.status, 'closed');
    expect(shift.variance, closeTo(-300, 0.001));

    final varianceTx = await (db.select(db.safeTransactions)
          ..where((t) =>
              t.category.equals('shift_variance') &
              t.referenceId.equals(shiftId)))
        .get();
    expect(varianceTx, hasLength(1));
    expect(varianceTx.single.safeId, cashSafeId,
        reason: 'التسوية على الدرج الذي وقع فيه العجز');
    expect(varianceTx.single.transactionType, 'payment');
    expect(varianceTx.single.amount, 300);

    final entries = await shiftJournals(shiftId);
    expect(entries, hasLength(1));
    expect(entries.single.description, contains('قيد فرق إقفال وردية'));
    expect(entries.single.description, contains('أغلقها: المدير سامي'),
        reason: 'المُغلِق مذكورٌ دائماً في وصف قيد التسوية');
    expect(entries.single.description, isNot(contains('اعتمد الفرق')),
        reason: 'لا معتمِد حين لا حدَّ حرجاً');
    final lines = await (db.select(db.journalEntryLines)
          ..where((l) => l.entryId.equals(entries.single.id)))
        .get();
    expect(lines.fold<double>(0, (a, l) => a + l.debit), 300);
    expect(lines.fold<double>(0, (a, l) => a + l.credit), 300);
  });

  test('فائض +٢٥٠ يُغلَق كذلك ويُرحَّل قيدُ الفائض', () async {
    final shiftId = await openAndLoad();
    final ctl = container.read(posClosingControllerProvider.notifier);
    ctl.updateActualCash(1250);

    expect(await ctl.handleClosing(printReport: false), isTrue);

    expect((await shiftRow(shiftId)).variance, closeTo(250, 0.001));
    final tx = await (db.select(db.safeTransactions)
          ..where((t) => t.category.equals('shift_variance')))
        .getSingle();
    expect(tx.transactionType, 'receipt');
    expect(tx.safeId, cashSafeId);
  });

  test('السببُ والمعتمِد يُكتبان في الملاحظة والتدقيق ووصف القيد', () async {
    final shiftId = await openAndLoad();
    final ctl = container.read(posClosingControllerProvider.notifier);
    ctl.updateActualCash(700);

    final closed = await ctl.handleClosing(
      printReport: false,
      varianceReason: 'عدٌّ ناقص بعد تسليم الدرج',
      varianceApprovedBy: 'المدير نادر',
    );

    expect(closed, isTrue);
    final shift = await shiftRow(shiftId);
    expect(shift.notes, contains('سبب الفرق: عدٌّ ناقص بعد تسليم الدرج'));
    expect(shift.notes, contains('اعتمد الفرق: المدير نادر'));

    final entry = (await shiftJournals(shiftId)).single;
    expect(entry.description, contains('أغلقها: المدير سامي'));
    expect(entry.description, contains('اعتمد الفرق: المدير نادر'));

    final audit = await (db.select(db.activityLogs)
          ..where((a) => a.action.equals('shift_variance_approved')))
        .get();
    expect(audit, hasLength(1));
    expect(audit.single.entityId, shiftId);
    expect(audit.single.description, contains('المدير سامي'));
    expect(audit.single.description, contains('المدير نادر'));
  });

  test('بلا معتمِد: لا سطرَ «اعتمد الفرق» ولا صفَّ تدقيق اعتماد', () async {
    final shiftId = await openAndLoad();
    final ctl = container.read(posClosingControllerProvider.notifier);
    ctl.updateActualCash(950);

    expect(await ctl.handleClosing(printReport: false), isTrue);

    expect((await shiftRow(shiftId)).notes, isNot(contains('اعتمد الفرق')));
    final audit = await (db.select(db.activityLogs)
          ..where((a) => a.action.equals('shift_variance_approved')))
        .get();
    expect(audit, isEmpty);
  });
}
