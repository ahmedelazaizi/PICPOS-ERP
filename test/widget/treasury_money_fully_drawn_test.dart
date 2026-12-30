// عرضُ المال في شاشة الخزينة — **لا رقمَ مقصوص** ولا فيضَ في سند القبض.
//
// على 1366×768 رُسمت شرائحُ الرصيد «…45,2» بدل «45,230.75»، وفاض حوارُ سند
// القبض 21px يميناً. والمقياسُ هنا **بخطّ Cairo الحقيقيّ** وعلى تركيب الشاشة
// نفسِه، لأن خطَّ الاختبار الافتراضيَّ لا يعطي عرضَ الأرقام الفعليّ.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/design_system/type_scale.dart';
import 'package:picpos_erp/core/theme/picpos_theme.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/accounting_repository.dart';
import 'package:picpos_erp/l10n/app_localizations.dart';
import 'package:picpos_erp/presentation/screens/treasury_screen.dart'
    show safeTransactionsProvider;
import 'package:picpos_erp/presentation/treasury_picpos/screens/treasury_picpos_screen.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/receipt_voucher_dialog_picpos.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/treasury_metrics_panel_picpos.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/treasury_movements_list_picpos.dart';

import '../helpers/real_cairo_font.dart';

const _sizes = [Size(1280, 720), Size(1366, 768), Size(1920, 1080)];
const _longSafeName = 'صندوق الكاشير الثاني — فرع العقبة التجاري';
const _costCenterName = 'مركز تكلفة المبيعات والتسويق — فرع العقبة';

class _Accounting implements IAccountingRepository {
  @override
  Future<List<CostCenter>> getActiveCostCenters() async => [
        CostCenter(
            id: 1,
            code: 'GEN',
            name: _costCenterName,
            isActive: true,
            createdAt: DateTime(2026),
            rowVersion: 1),
      ];
  @override
  Future<List<Account>> getAllAccounts() async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SafeData _safe(int id, String name, String type, double balance,
        {bool isDefault = false}) =>
    SafeData(
        id: id,
        name: name,
        safeType: type,
        balance: balance,
        isDefault: isDefault,
        isActive: true);

Future<void> _beat(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)));
    await tester.pump(const Duration(milliseconds: 40));
  }
}

Future<void> _mount(
  WidgetTester tester,
  Size size,
  Widget home, {
  required List<SafeData> safes,
  double total = 0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.runAsync(loadRealCairoFont);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      scopedSafesProvider.overrideWith((ref) => Stream.value(safes)),
      safeTransactionsProvider.overrideWith((ref) => Stream.value([])),
      treasuryPicposPartyNamesProvider
          .overrideWith((ref) async => <int, String>{}),
      totalCashBalanceProvider.overrideWith((ref) => AsyncData(total)),
      allPartiesProvider.overrideWith((ref) => Stream.value([])),
      accountingRepositoryProvider.overrideWithValue(_Accounting()),
      currentUserPermissionsProvider
          .overrideWith((ref) async => const ['treasury_view']),
    ],
    child: MaterialApp(
      theme: PicPosTheme.lightTheme,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: home,
    ),
  ));
  await _beat(tester);
}

/// النصُّ مرسومٌ كاملاً: لا قصَّ ولا علامةَ حذف، ولا يخرج عن حدود [box].
/// ويُرجِع حجمَ الخطّ الفعليَّ على الشاشة بعد أيّ تصغير.
double _expectFullyDrawn(
    WidgetTester tester, Finder text, Finder box, String what) {
  expect(text, findsOneWidget, reason: what);
  final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: text, matching: find.byType(RichText)));
  expect(paragraph.didExceedMaxLines, isFalse, reason: '$what مقصوص');
  expect(
    paragraph.size.width,
    greaterThanOrEqualTo(
        paragraph.getMaxIntrinsicWidth(double.infinity) - .5),
    reason: '$what لم يأخذ عرضَه الكامل',
  );
  final painted = MatrixUtils.transformRect(
      paragraph.getTransformTo(null), Offset.zero & paragraph.size);
  final bounds = tester.getRect(box);
  expect(painted.left, greaterThanOrEqualTo(bounds.left - .5), reason: what);
  expect(painted.right, lessThanOrEqualTo(bounds.right + .5), reason: what);
  return paragraph.text.style!.fontSize! * painted.width / paragraph.size.width;
}

void main() {
  // العناصرُ المحاسبيّة هنا من «الكاملة»؛ والافتراضيُّ في الاختبارات «لايت».
  EffectiveEdition.debugOverride = 'full';
  setUp(() => EffectiveEdition.debugOverride = 'full');
  tearDown(() => EffectiveEdition.debugOverride = null);
  // خاناتُ الدينار الثلاث (خاناتُ العملة الافتراضيّة).
  final money = NumberFormat('#,##0.000', 'ar');

  group('بطاقةُ إجمالي رصيد الخزائن', () {
    final cases = <String, List<double>>{
      'أرقام اللقطة': [13195.5, 45230.75, 310],
      'أرقام كبيرة': [9999999.999, 9999999.999, 9999999.999],
    };
    for (final size in _sizes) {
      for (final entry in cases.entries) {
        testWidgets('${size.width.toInt()} — ${entry.key}: المبالغُ كاملة',
            (tester) async {
          final values = entry.value;
          final total = values.fold<double>(0, (sum, v) => sum + v);
          await _mount(
            tester,
            size,
            const TreasuryPicposScreen(),
            total: total,
            safes: [
              _safe(1, 'الصندوق الرئيسي', 'cash', values[0], isDefault: true),
              _safe(2, 'البنك العربي', 'bank', values[1]),
              _safe(3, 'محفظة كليك', 'click', values[2]),
            ],
          );

          final panel = find.byType(TreasuryMetricsPanelPicpos);
          final chips = find.byType(PicPosTreasurySplitChips);
          // الرقمُ نفسُه يظهر أيضاً في بطاقات الصناديق تحت، وقد يتساوى بين
          // الشرائح — فيُبحث داخلَ الشرائح ويُقاس كلُّ ظهورٍ على حدة.
          for (final value in values.toSet()) {
            final found = find.descendant(
                of: chips, matching: find.text(money.format(value)));
            expect(found, findsNWidgets(values.where((v) => v == value).length));
            for (var i = 0; i < found.evaluate().length; i++) {
              final drawn = _expectFullyDrawn(
                  tester, found.at(i), chips, 'شريحة ${money.format(value)}');
              // التصغيرُ وحدَه لا يكفي: رقمٌ كاملٌ لا يُقرأ ليس إصلاحاً.
              expect(drawn, greaterThanOrEqualTo(FontScale.compat95),
                  reason: 'شريحة ${money.format(value)} صغيرةٌ جدّاً: $drawn');
            }
          }
          _expectFullyDrawn(
              tester,
              find.descendant(of: panel, matching: find.text(money.format(total))),
              panel,
              'المجموع ${money.format(total)}');
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 6));
        });
      }
    }
  });

  group('حوارُ سند القبض', () {
    for (final size in _sizes) {
      testWidgets('${size.width.toInt()} — اسمُ صندوقٍ طويلٌ بلا فيض',
          (tester) async {
        await _mount(
          tester,
          size,
          Builder(
              builder: (context) => Scaffold(
                      body: TextButton(
                    onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => const ReceiptVoucherDialogPicpos()),
                    child: const Text('افتح'),
                  ))),
          safes: [
            _safe(1, 'الصندوق الرئيسي', 'cash', 100, isDefault: true),
            _safe(2, _longSafeName, 'cash', 850),
          ],
        );
        await tester.tap(find.text('افتح'));
        await _beat(tester);

        expect(find.text(_longSafeName, skipOffstage: false), findsOneWidget);
        expect(find.text('مركز التكلفة *'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // وبعد الاختيار أيضاً: الاسمُ الطويلُ معروضاً في الحقل نفسِه.
        for (final (field, name) in [
          (find.byType(DropdownButtonFormField<int>), _longSafeName),
          (find.byType(DropdownButtonFormField<int?>), _costCenterName),
        ]) {
          await tester.ensureVisible(field);
          await tester.tap(field);
          await _beat(tester);
          await tester.tap(find.text(name).last);
          await _beat(tester);
          expect(tester.takeException(), isNull, reason: name);
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 6));
      });
    }
  });
}
