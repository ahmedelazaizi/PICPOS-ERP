import '../../../core/edition/edition_features.dart';
import '../../../core/permissions/fiscal_permission_codes.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../services/api/edition_route_gate.dart' show kLiteBlockedModules;

/// بادئاتُ رموز الصلاحيات التي تتبع وحداتٍ خارج «لايت».
///
/// مشتقّةٌ من `kLiteBlockedModules` نفسِها (لا قائمة ثانية تنحرف): كلُّ وحدةٍ
/// تحجبها بوابةُ الإصدار في الخادم تُخفى رموزُها (`accounting_` و`hr_` و
/// `einvoice_`...). والأصولُ الثابتة (`fixed_assets`) رموزُها في الماستر تبدأ
/// بـ`assets_` فتُضاف بادئتُها الفعلية مع `fixed_assets_`.
List<String> get liteHiddenPermissionPrefixes => <String>[
      for (final module in kLiteBlockedModules) '${module}_',
      'assets_',
    ];

/// رموزٌ محاسبيةٌ بلا بادئة وحدة. وpprove_journal ليس منها: إلغاءُ مرتجع
/// المبيعات يطلبه، فيبقى باسم أثره (lite_wording.dart).
const Set<String> kLiteHiddenPermissionCodes = <String>{
  PermissionCodes.deletePostedJournal,
  PermissionCodes.deleteFiscalYear,
  PermissionCodes.modifyClosedPeriod,
  FiscalPermissionCodes.fiscalPeriodClose,
  FiscalPermissionCodes.fiscalYearClose,
  PermissionCodes.commercialPapersManage,
  PermissionCodes.inventoryReclassify,
};

/// هل [code] رمزٌ يُخفى من قوائم الصلاحيات؟ في «الكاملة» لا يُخفى شيء.
bool isHiddenFromEdition(String code) {
  if (!isLiteEdition()) return false;
  if (kLiteHiddenPermissionCodes.contains(code)) return true;
  for (final prefix in liteHiddenPermissionPrefixes) {
    if (code.startsWith(prefix)) return true;
  }
  return false;
}
