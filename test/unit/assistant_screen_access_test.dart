// المساعد الذكي (التوجيه العميق، الدفعة أ) — رسائلُ «غير متاحة» الثلاث وإخفاءُ
// الزرّ: خارجَ الباقة ≠ تنقصه صلاحية ≠ مجهولة، ولا تتداخل.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_screen_access.dart';
import 'package:picpos_permissions/picpos_permissions.dart';

void main() {
  final package = {ScreenId.fiscalYear, ScreenId.customers};

  group('assistantDenialMessage', () {
    test('🔴 خارجَ الباقة ⇒ «ليست ضمن باقتك» (حتى لو سُمح بالفهرس)', () {
      final msg = assistantDenialMessage('stockRequisitions',
          packageScreens: package,
          allowedIndexes: [ScreenId.stockRequisitions.navigationIndex]);
      expect(msg, 'هذه الشاشة ليست ضمن باقتك الحالية.');
    });

    test('🔴 ضمن الباقة وتنقصه صلاحية ⇒ يسمّي الصلاحية بالعربي', () {
      final msg = assistantDenialMessage('fiscalYear',
          packageScreens: package, allowedIndexes: const []);
      final name =
          PermissionRegistry.byLegacyCode(PermissionCodes.settingsView)!.nameAr;
      expect(msg, 'تحتاج صلاحية «$name» — يمنحها مدير النظام.');
      expect(msg, isNot(contains('باقتك')));
    });

    test('ضمن الباقة ومسموح ⇒ لا رفض', () {
      expect(
          assistantDenialMessage('fiscalYear',
              packageScreens: package,
              allowedIndexes: [ScreenId.fiscalYear.navigationIndex]),
          isNull);
    });

    test('تعذّر حسابُ المسموح ⇒ لا رفضَ هنا (الحكمُ لحارس التنقّل)', () {
      expect(
          assistantDenialMessage('fiscalYear',
              packageScreens: package, allowedIndexes: null),
          isNull);
    });

    test('مرجعٌ مجهول ⇒ «تعذّر فتح هذه الشاشة»', () {
      expect(
          assistantDenialMessage('لا_شاشة',
              packageScreens: package, allowedIndexes: const []),
          'تعذّر فتح هذه الشاشة.');
    });
  });

  group('assistantShowsOpenButton (س10)', () {
    test('🔴 شاشةٌ معروفةٌ خارجَ الباقة ⇒ لا زرّ', () {
      expect(assistantShowsOpenButton('stockRequisitions', package), isFalse);
      expect(assistantShowsOpenButton('parties', package), isFalse);
    });

    test('ضمن الباقة ⇒ زرّ (حتى لو تنقصه صلاحيةٌ: يُشرَح السببُ عند الضغط)', () {
      expect(assistantShowsOpenButton('fiscalYear', package), isTrue);
    });

    test('مجهولٌ ⇒ يبقى الزرّ ليبيّن سببَ التعذّر', () {
      expect(assistantShowsOpenButton('لا_شاشة', package), isTrue);
    });
  });
}
