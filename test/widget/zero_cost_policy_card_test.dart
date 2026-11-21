// بطاقةُ «سياسة التكلفة الصفرية» في إعدادات PicPos: ثلاثُ قيمٍ بأسماءٍ عربية
// وشرحٍ لكلٍّ منها (ولخطر «السماح»)، تُحفظ بالمفتاح القائم `zero_cost_policy`
// عبر مستودع الإعدادات، ومحميّةٌ بـ`settings_zero_cost_policy_edit`.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/auth_providers.dart'
    show hasPermissionProvider;
import 'package:picpos_erp/data/providers/repository_providers.dart'
    show settingsRepositoryProvider;
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/presentation/settings_picpos/widgets/zero_cost_policy_card.dart';

class _FakeSettings implements ISettingsRepository {
  final Map<String, String> store;
  _FakeSettings(this.store);
  @override
  Future<String?> getSetting(String key) async => store[key];
  @override
  Future<void> saveSetting(String key, String value) async =>
      store[key] = value;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  Future<void> pump(
    WidgetTester t,
    Map<String, String> store, {
    bool canEdit = true,
  }) =>
      t.pumpWidget(ProviderScope(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(_FakeSettings(store)),
          hasPermissionProvider.overrideWith((ref, code) async {
            expect(code, PermissionCodes.settingsZeroCostPolicyEdit);
            return canEdit;
          }),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: ZeroCostPolicyCard()),
          ),
        ),
      ));

  SegmentedButton<String> selector(WidgetTester t) =>
      t.widget<SegmentedButton<String>>(
          find.byKey(const Key('zero_cost_policy_selector')));

  testWidgets('المفتاحُ غائبٌ ⇒ «منع (افتراضي)» محدّد، والأسماءُ الثلاثة ظاهرة',
      (t) async {
    await pump(t, {});
    await t.pumpAndSettle();

    expect(selector(t).selected, {'block'});
    expect(find.text('منع (افتراضي)'), findsOneWidget);
    expect(find.text('تحذير وتسجيل'), findsOneWidget);
    expect(find.text('سماح صامت'), findsOneWidget);
    expect(find.byKey(const Key('zero_cost_policy_desc')), findsOneWidget);
  });

  testWidgets('القيمُ المخزَّنة تُعرض بعد إعادة البناء', (t) async {
    await pump(t, {'zero_cost_policy': 'allow'});
    await t.pumpAndSettle();
    expect(selector(t).selected, {'allow'});
    // شرحُ «السماح» يذكر الخطر (أرباحٌ مبالغٌ فيها / قيودٌ بلا تكلفة).
    final desc = t.widget<Text>(find.byKey(const Key('zero_cost_policy_desc')));
    expect(desc.data, contains('خطر'));
  });

  testWidgets('قيمةٌ مجهولةٌ تُعرض كـ«منع» (نفسُ ما يطبّقه الخادم)', (t) async {
    await pump(t, {'zero_cost_policy': 'garbage'});
    await t.pumpAndSettle();
    expect(selector(t).selected, {'block'});
  });

  testWidgets('الاختيارُ يُحفظ بالمفتاح القائم zero_cost_policy', (t) async {
    final store = <String, String>{};
    await pump(t, store);
    await t.pumpAndSettle();

    await t.tap(find.text('تحذير وتسجيل'));
    await t.pumpAndSettle();
    expect(store['zero_cost_policy'], 'warn');

    await t.tap(find.text('سماح صامت'));
    await t.pumpAndSettle();
    expect(store['zero_cost_policy'], 'allow');

    await t.tap(find.text('منع (افتراضي)'));
    await t.pumpAndSettle();
    expect(store['zero_cost_policy'], 'block');
  });

  testWidgets('بلا الصلاحية: الاختيارُ معطَّلٌ ولا يُحفظ شيء ويظهر السبب',
      (t) async {
    final store = {'zero_cost_policy': 'block'};
    await pump(t, store, canEdit: false);
    await t.pumpAndSettle();

    expect(selector(t).onSelectionChanged, isNull);
    expect(find.byKey(const Key('zero_cost_policy_no_permission')),
        findsOneWidget);
    await t.tap(find.text('سماح صامت'), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(store['zero_cost_policy'], 'block');
  });
}
