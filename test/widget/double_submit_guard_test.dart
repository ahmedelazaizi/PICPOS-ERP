// E-3: ضغطتان سريعتان على «حفظ» لا تُنشئان سجلّاً مرّتين (إضافة العميل السريعة).
// حالتا حجز الموعد وحجز الطاولة حُذفتا: الحجوزات أُلغيت نهائياً (قرار المالك 2026-11).
//
// الإنشاءُ يُعلَّق على Completer حتى يبقى الحفظُ "في الطيران" أثناء الضغطة
// الثانية.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/party_name_search_provider.dart';
import 'package:picpos_erp/domain/repositories/accounting_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/presentation/screens/parties/providers/party_groups_controller.dart'
    show activePartyGroupsProvider;
import 'package:picpos_erp/presentation/parties_picpos/dialogs/add_party_dialog_picpos.dart';

class _FakeAccounting implements IAccountingRepository {
  @override
  Future<List<CostCenter>> getActiveCostCenters() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

class _FakeParties implements IPartiesRepository {
  int inserts = 0;
  final gate = Completer<int>();

  @override
  Future<int> insertParty(PartiesCompanion party) {
    inserts++;
    return gate.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

/// لا يُستعمل `pumpAndSettle` حيث تدور مؤشّراتُ تحميلٍ بلا نهاية.
Future<void> _pumpFrames(WidgetTester tester, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 5));
}

void main() {
  Future<void> bigScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  testWidgets('إضافة عميلٍ سريعة: نقرتان سريعتان ⇒ إدراجٌ واحد', (tester) async {
    await bigScreen(tester);
    final fake = _FakeParties();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // الحوارُ صار يستشير البحثَ المطبَّع قبل الحفظ (و-4: تحذيرٌ استشاريّ)،
          // فيُستبدَل هنا بنتيجةٍ فارغة كي يبقى الاختبارُ على حارس النقر المزدوج وحده.
          partyNameMatchesProvider.overrideWith((ref, name) async => const []),
          partiesRepositoryProvider.overrideWithValue(fake),
          accountingRepositoryProvider.overrideWithValue(_FakeAccounting()),
          allBranchesProvider.overrideWith((ref) => Stream.value(const [])),
          activePartyGroupsProvider
              .overrideWith((ref) => Stream.value(const [])),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showAddPartyDialogPicpos(context, ref,
                    initialName: 'منى'),
                child: const Text('افتح'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('افتح'));
    await _pumpFrames(tester);

    final save = find.widgetWithText(ElevatedButton, 'حفظ');
    await tester.tap(save);
    await tester.tap(save, warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(fake.inserts, 1, reason: 'الضغطةُ الثانية أنشأت عميلاً مكرّراً');

    fake.gate.complete(7);
    await _pumpFrames(tester);
    expect(fake.inserts, 1);
    await _finish(tester);
  });
}