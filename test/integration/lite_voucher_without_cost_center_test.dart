// «لايت» لا تسأل عن مركز التكلفة، والسندُ يُحفظ وقيدُه يحمل مركزاً صحيحاً:
// مركزَ الخزنة، وإلا مركزَ الفرع. و«الكاملة» تبقى تشترط الاختيار.
import 'package:drift/drift.dart' hide isNull, isNotNull, Column;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/l10n/app_localizations.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/payment_voucher_dialog_picpos.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/receipt_voucher_dialog_picpos.dart';

import '../helpers/pumped_db.dart';
import '../scenarios/scenario_world.dart';

class _SignedIn extends AuthNotifier {
  _SignedIn(this.userId);
  final int userId;
  @override
  AuthState build() => AuthState(
      isAuthenticated: true,
      userWithRole: UserWithRole(
        user: User(
            id: userId, username: 'scenario_user', passwordHash: '', //
            passwordSalt: '', displayName: 'كاشير', defaultScreen: '0',
            isLocked: false, isActive: true, discountLimitIsPercent: true,
            forcePasswordChange: false, createdAt: DateTime(2026), rowVersion: 1),
      ));
}

enum _Voucher {
  receipt('receipt_voucher', 'تم حفظ سند القبض بنجاح'),
  payment('payment_voucher', 'تم حفظ سند الصرف بنجاح');

  const _Voucher(this.reference, this.saved);
  final String reference;
  final String saved;
}

void main() {
  setUp(() {
    // سلسلةُ كتابة السجلّ ساكنةٌ: ملفُّها يعلّق الاختبارَ التالي في الملف نفسِه.
    DiagnosticLogger.enableTestMode();
  });
  tearDown(() => EffectiveEdition.debugOverride = null);

  Future<void> beat(WidgetTester tester, [int count = 25]) async {
    for (var i = 0; i < count; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> run(
    WidgetTester tester, {
    required String edition,
    required _Voucher voucher,
    required bool safeHasCenter,
  }) async {
    EffectiveEdition.debugOverride = edition;
    tester.view.physicalSize = const Size(1600, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late ScenarioWorld world;
    late Party party;
    late SafeData safe;
    late int branchCenter, safeCenter;
    await pumpedDb(tester, () async {
      world = await ScenarioWorld.create();
      final db = world.db;
      Future<int> center(String code) => db.into(db.costCenters).insert(
          CostCentersCompanion.insert(
              code: code, name: code, globalId: Value('gid-$code')));
      branchCenter = await center('CC-BRANCH');
      safeCenter = await center('CC-SAFE');
      final branch = await db.into(db.branches).insert(BranchesCompanion.insert(
          name: 'فرع لايت',
          costCenterId: Value(branchCenter),
          globalId: const Value('gid-branch-lite')));
      await (db.update(db.safes)..where((s) => s.id.equals(world.cashSafeId)))
          .write(SafesCompanion(
        branchId: Value(branch),
        balance: const Value(500),
        costCenterId: Value(safeHasCenter ? safeCenter : null),
      ));
      final id = voucher == _Voucher.receipt
          ? await world.addCustomer('عميل لايت')
          : await world.addSupplier('مورد لايت');
      party = (await db.getPartyById(id))!;
      safe = SafeData(
          id: world.cashSafeId, name: 'الصندوق', safeType: 'cash', //
          balance: 500, isDefault: true, isActive: true, branchId: branch);
    });
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(world.db),
      accountingServiceProvider.overrideWith(
          (ref) => world.container.read(accountingServiceProvider)),
      authProvider.overrideWith(() => _SignedIn(world.userId)),
      isClientModeProvider.overrideWithValue(false),
      activeBranchIdProvider.overrideWith((ref) async => safe.branchId!),
      allPartiesProvider.overrideWith((ref) => Stream.value([party])),
      scopedSafesProvider.overrideWith((ref) => Stream.value([safe])),
      currentUserPermissionsProvider
          .overrideWith((ref) async => const ['treasury_view']),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('ar')],
        locale: const Locale('ar'),
        home: Builder(
            builder: (context) => Scaffold(
                    body: TextButton(
                  onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => voucher == _Voucher.receipt
                          ? ReceiptVoucherDialogPicpos(initialParty: party)
                          : PaymentVoucherDialogPicpos(initialParty: party)),
                  child: const Text('افتح'),
                ))),
      ),
    ));
    await beat(tester);
    await tester.tap(find.text('افتح'));
    await beat(tester);
    await tester.enterText(find.widgetWithText(TextField, 'المبلغ'), '25');
    await beat(tester);
    final picker = find.byType(DropdownButtonFormField<int>);
    await tester.ensureVisible(picker);
    await tester.tap(picker);
    await beat(tester);
    await tester.tap(find.text('الصندوق').last);
    await beat(tester);
    await tester.tap(find.text('حفظ'));
    await beat(tester, 100);

    Future<List<JournalEntryData>> entries() =>
        (world.db.select(world.db.journalEntries)
              ..where((e) => e.referenceType.equals(voucher.reference)))
            .get();
    if (edition == 'full') {
      expect(find.text('الرجاء اختيار مركز التكلفة'), findsOneWidget);
      expect(await pumpedDb(tester, entries), isEmpty);
    } else {
      expect(find.text(voucher.saved), findsOneWidget);
      final posted = await pumpedDb(tester, entries);
      expect(posted, hasLength(1), reason: 'القيدُ التلقائيُّ يبقى في الخلفية');
      expect(posted.single.isPosted, isTrue);
      expect(
          posted.single.costCenterId, safeHasCenter ? safeCenter : branchCenter);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
    await pumpedDb(tester, world.dispose);
  }

  for (final v in _Voucher.values) {
    testWidgets('لايت: ${v.name} بمركز الخزنة', (tester) async {
      await run(tester, edition: 'lite', voucher: v, safeHasCenter: true);
    });
    testWidgets('لايت: ${v.name} بمركز الفرع حين لا مركز للخزنة',
        (tester) async {
      await run(tester, edition: 'lite', voucher: v, safeHasCenter: false);
    });
    testWidgets('الكاملة: ${v.name} يشترط اختيار المركز', (tester) async {
      await run(tester, edition: 'full', voucher: v, safeHasCenter: true);
    });
  }
}