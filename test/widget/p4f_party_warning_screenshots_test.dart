// P4-و dialogs: duplicate-name warning (two matches / opposite role) and the
// plain add dialog with no warning. Screenshots go to D:\qa\screens\p4f only
// when P4F_SNAPSHOTS=1; the assertions always run.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/party_name_search_provider.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/party_name_match.dart';
import 'package:picpos_erp/domain/repositories/accounting_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/presentation/parties_picpos/dialogs/add_party_dialog_picpos.dart';
import 'package:picpos_erp/presentation/parties_picpos/dialogs/party_name_warning.dart';
import 'package:picpos_erp/presentation/screens/parties/providers/party_groups_controller.dart';

import '../helpers/screenshot_fonts.dart';

final bool _kSnapshots = Platform.environment['P4F_SNAPSHOTS'] == '1';
const _kShotDir = r'D:\qa\screens\p4f';
final _shotKey = GlobalKey();

const _customer = PartyNameMatch(id: 1, name: 'أحمد', isCustomer: true,
    isSupplier: false, accountCode: '1121-00001', balance: 150, phone: '0790000000');
const _supplier = PartyNameMatch(id: 2, name: 'احمد', isCustomer: false,
    isSupplier: true, accountCode: '2111-00001', balance: -42, phone: null);

class _Parties implements IPartiesRepository {
  int inserts = 0;
  @override
  Future<int> insertParty(PartiesCompanion party) async => ++inserts;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Accounts implements IAccountingRepository {
  @override
  Future<List<CostCenter>> getActiveCostCenters() async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _snap(WidgetTester tester, String name) async {
  if (!_kSnapshots) return;
  final boundary =
      tester.renderObject<RenderRepaintBoundary>(find.byKey(_shotKey));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_kShotDir\\$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(loadScreenshotFonts);

  Future<void> host(WidgetTester tester, Widget Function(BuildContext, WidgetRef) button,
      {double width = 1366, List<Override> overrides = const []}) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(RepaintBoundary(
      key: _shotKey,
      child: ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          builder: (context, child) =>
              Directionality(textDirection: TextDirection.rtl, child: child!),
          home: Consumer(
              builder: (context, ref, _) => Scaffold(body: button(context, ref))),
        ),
      ),
    ));
  }

  for (final width in [1366.0, 1920.0]) {
    testWidgets('warning with two matches (customer + supplier) @$width',
        (tester) async {
      await host(tester, (context, ref) => TextButton(
          onPressed: () => showPartyNameWarning(context, [_customer, _supplier],
              isCustomer: true),
          child: const Text('open')), width: width);
      await tester.tap(find.text('open'));
      await _frames(tester);
      expect(find.textContaining('1121-00001'), findsWidgets);
      expect(find.textContaining('2111-00001'), findsWidgets);
      expect(find.text('حفظ كطرف جديد'), findsOneWidget);
      await _snap(tester, '01_warning_two_matches_${width.toInt()}');
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('opposite-role warning @$width', (tester) async {
      await host(tester, (context, ref) => TextButton(
          onPressed: () => showPartyNameWarning(context, [_supplier],
              isCustomer: true),
          child: const Text('open')), width: width);
      await tester.tap(find.text('open'));
      await _frames(tester);
      expect(find.textContaining('موجود كمورد برقم حساب'), findsOneWidget);
      expect(find.textContaining('2111-00001'), findsWidgets);
      await _snap(tester, '02_warning_opposite_role_${width.toInt()}');
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('plain add dialog shows no warning and saves @$width',
        (tester) async {
      final parties = _Parties();
      final db = AppDatabase.forTesting();
      await tester.runAsync(() => db.customSelect('SELECT 1').get());
      await host(tester, (context, ref) => TextButton(
          onPressed: () => showAddPartyDialogPicpos(context, ref,
              initialName: 'اسم فريد'),
          child: const Text('open')), width: width, overrides: [
        databaseProvider.overrideWithValue(db),
        partiesRepositoryProvider.overrideWithValue(parties),
        accountingRepositoryProvider.overrideWithValue(_Accounts()),
        allBranchesProvider.overrideWith((ref) => Stream.value(const [])),
        activePartyGroupsProvider.overrideWith((ref) => Stream.value(const [])),
        partyNameMatchesProvider.overrideWith((ref, name) async => const []),
      ]);
      await tester.tap(find.text('open'));
      await _frames(tester);
      await _snap(tester, '03_add_dialog_no_warning_${width.toInt()}');
      await tester.tap(find.widgetWithText(ElevatedButton, 'حفظ'));
      await _frames(tester);
      expect(find.text('حفظ كطرف جديد'), findsNothing);
      expect(parties.inserts, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(db.close);
      await tester.pump(const Duration(seconds: 5));
    });
  }
}
