// «اكتمال الضريبة — الجزء 2»: الرقم الضريبي للعميل والمورد في حوار الطرف الحي.
//
// المقيس: الحقل يظهر في الإضافة والتعديل لكلٍّ من العميل والمورد، ويُحفَظ في
// العمود القائم `parties.taxId` عبر المستودع الحقيقيّ، ويُقصّ، ويبقى `null`
// حين يُترك فارغاً (انحدار: الإضافة بلا رقم تعمل كما قبل).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' show Value;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/party_name_search_provider.dart';
import 'package:picpos_erp/domain/repositories/accounting_repository.dart';
import 'package:picpos_erp/presentation/parties_picpos/dialogs/add_party_dialog_picpos.dart';
import 'package:picpos_erp/presentation/parties_picpos/dialogs/party_dialog_fields_picpos.dart';
import 'package:picpos_erp/presentation/parties_picpos/system_party_badge.dart';
import 'package:picpos_erp/presentation/screens/parties/providers/party_groups_controller.dart';

class _Accounts implements IAccountingRepository {
  @override
  Future<List<CostCenter>> getActiveCostCenters() async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _frames(WidgetTester tester, [int n = 10]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Finder get _taxField => find.descendant(
    of: find.byType(PartyTaxIdField), matching: find.byType(TextField));

Future<AppDatabase> _open(
  WidgetTester tester, {
  required void Function(BuildContext, WidgetRef, Party?) onOpen,
  Future<Party?> Function(AppDatabase db)? seed,
}) async {
  tester.view.physicalSize = const Size(1400, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final db = AppDatabase.forTesting();
  await tester.runAsync(() => db.customSelect('SELECT 1').get());
  final seeded = seed == null ? null : await tester.runAsync(() => seed(db));
  await tester.pumpWidget(ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      accountingRepositoryProvider.overrideWithValue(_Accounts()),
      allBranchesProvider.overrideWith((ref) => Stream.value(const [])),
      activePartyGroupsProvider.overrideWith((ref) => Stream.value(const [])),
      partyNameMatchesProvider.overrideWith((ref, name) async => const []),
      // ج1: الحوارُ يقرأ أدوارَ الأطراف النظاميّة (حدُّ «عميل نقدي»)؛ بلا override يفتح تيّارَ قاعدةٍ حيّاً فيعلق الاختبار.
      systemPartyRolesProvider.overrideWith((ref) async => const <int, String>{}),
    ],
    child: MaterialApp(
      home: Consumer(
        builder: (context, ref, _) => Scaffold(
          body: TextButton(
            onPressed: () => onOpen(context, ref, seeded),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await _frames(tester, 6);
  return db;
}

Future<void> _closeAll(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.runAsync(db.close);
  await tester.pump(const Duration(seconds: 5));
}

Future<List<Party>> _parties(WidgetTester tester, AppDatabase db) async =>
    (await tester.runAsync(() => db.select(db.parties).get()))!
        .where((p) => !p.isSystemDefault && p.name == 'طرف اختبار')
        .toList();

void main() {
  group('normalizePartyTaxId', () {
    test('يقصّ المسافات فقط ولا يفرض صيغة', () {
      expect(normalizePartyTaxId('  12345678  '), '12345678');
      expect(normalizePartyTaxId('\t٣٤٤-228 \n'), '٣٤٤-228');
      expect(normalizePartyTaxId('ab 12'), 'ab 12',
          reason: 'لا تحقق من الصيغة ولا حذف للمسافات الداخلية');
    });

    test('الفارغ أو المسافات وحدها ⇒ null', () {
      expect(normalizePartyTaxId(''), isNull);
      expect(normalizePartyTaxId('   \t '), isNull);
    });
  });

  for (final type in ['customer', 'supplier']) {
    final isSupplier = type == 'supplier';

    testWidgets('إضافة $type: الحقل ظاهرٌ ويُحفَظ مقصوصاً', (tester) async {
      final db = await _open(tester,
          onOpen: (c, r, _) => showAddPartyDialogPicpos(c, r,
              initialType: type, initialName: 'طرف اختبار'));
      expect(_taxField, findsOneWidget);
      await tester.enterText(_taxField, '  310123456  ');
      await tester.tap(find.widgetWithText(ElevatedButton, 'حفظ'));
      await _frames(tester);

      final rows = await _parties(tester, db);
      expect(rows, hasLength(1));
      expect(rows.single.taxId, '310123456');
      expect(rows.single.isSupplier, isSupplier);
      await _closeAll(tester, db);
    });

    testWidgets('إضافة $type بلا رقم: يبقى taxId فارغاً (انحدار)',
        (tester) async {
      final db = await _open(tester,
          onOpen: (c, r, _) => showAddPartyDialogPicpos(c, r,
              initialType: type, initialName: 'طرف اختبار'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'حفظ'));
      await _frames(tester);

      final rows = await _parties(tester, db);
      expect(rows, hasLength(1));
      expect(rows.single.taxId, isNull);
      await _closeAll(tester, db);
    });

    testWidgets('إضافة $type بمسافاتٍ فقط ⇒ null لا نصٌّ فارغ',
        (tester) async {
      final db = await _open(tester,
          onOpen: (c, r, _) => showAddPartyDialogPicpos(c, r,
              initialType: type, initialName: 'طرف اختبار'));
      await tester.enterText(_taxField, '    ');
      await tester.tap(find.widgetWithText(ElevatedButton, 'حفظ'));
      await _frames(tester);

      expect((await _parties(tester, db)).single.taxId, isNull);
      await _closeAll(tester, db);
    });

    testWidgets('تعديل $type: يُعرَض الرقم الحاليّ ويُحدَّث', (tester) async {
      final db = await _open(
        tester,
        seed: (db) async {
          final id = await db.insertParty(PartiesCompanion.insert(
              name: 'طرف اختبار',
              isCustomer: Value(!isSupplier),
              isSupplier: Value(isSupplier),
              taxId: const Value('111222')));
          return db.getPartyById(id);
        },
        onOpen: (c, r, p) => showEditPartyDialogPicpos(c, r, p!),
      );
      expect(_taxField, findsOneWidget);
      expect(tester.widget<TextField>(_taxField).controller!.text, '111222');
      await tester.enterText(_taxField, ' 999888 ');
      await tester.tap(find.widgetWithText(ElevatedButton, 'حفظ'));
      await _frames(tester);
      expect((await _parties(tester, db)).single.taxId, '999888');
      await _closeAll(tester, db);
    });

    testWidgets('تعديل $type: مسحُ الحقل يُفرغ الرقمَ (null)', (tester) async {
      final db = await _open(
        tester,
        seed: (db) async {
          final id = await db.insertParty(PartiesCompanion.insert(
              name: 'طرف اختبار',
              isCustomer: Value(!isSupplier),
              isSupplier: Value(isSupplier),
              taxId: const Value('111222')));
          return db.getPartyById(id);
        },
        onOpen: (c, r, p) => showEditPartyDialogPicpos(c, r, p!),
      );
      await tester.enterText(_taxField, '');
      await tester.tap(find.widgetWithText(ElevatedButton, 'حفظ'));
      await _frames(tester);
      expect((await _parties(tester, db)).single.taxId, isNull);
      await _closeAll(tester, db);
    });
  }
}