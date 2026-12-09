// دعمُ «الإجراء» (التوجيه العميق) في واجهة المساعد: ملخّصُ المرشّحات التي
// ستُطبَّق، وشرطُ ظهور الزرّ (صلاحيةُ المدخل **بلا موافقة مدير**)، ونصُّ
// إشعار «فُتح …». دوالُّ خالصةٌ بلا ودجت لتُختبَر منفردة.
//
// ⚠️ لا `tr()` في مُهيِّئات نهائيّة ولا تحت `switch`: كلُّ النصوص تُبنى داخل
// الدوالّ بسلاسل `if`.
import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:picpos_permissions/picpos_permissions.dart';

import '../../core/i18n/tr.dart';
import '../../core/permissions/permission_codes.dart';
import '../widgets/permission_guard.dart' show hasPermissionWithAdminBypass;

/// رقاقةُ مرشّحٍ: [id] مفتاحٌ للاختبار، و[text] ما يُعرَض.
class AssistantActionChip {
  const AssistantActionChip(this.id, this.text);
  final String id;
  final String text;
}

String _d(DateTime d) => '${d.day}/${d.month}/${d.year}';

/// فترةٌ بتواريخَ صريحةٍ دائماً (ليتأكّد المستخدمُ أنّ «الشهر اللي فات» فُهم
/// فبراير): الفترةُ المخصّصةُ عنوانُها تواريخُها، وغيرُها «اسمُها (التواريخ)».
String assistantPeriodText(AssistantPeriod p) {
  if (p.kind == AssistantPeriodKind.custom) return p.label;
  // «حتى 31/12/2025»: تاريخٌ واحدٌ (بدايةُ الشهر وراءه تفصيلٌ لا يُعرَض).
  if (p.kind == AssistantPeriodKind.asOf) return p.label;
  final explicit = (p.from.year == p.to.year &&
          p.from.month == p.to.month &&
          p.from.day == p.to.day)
      ? _d(p.from)
      : '${_d(p.from)} — ${_d(p.to)}';
  if (p.label.contains(explicit)) return p.label;
  return '${p.label} ($explicit)';
}

/// المرشّحاتُ التي ستُطبَّق على الشاشة الهدف، بترتيبٍ ثابت.
List<AssistantActionChip> assistantActionChips(AssistantAction a) {
  final out = <AssistantActionChip>[];
  final period = a.period;
  if (period != null && !a.ignored.contains('period')) {
    out.add(AssistantActionChip(
        'period', tr('الفترة: {p0}', {'p0': assistantPeriodText(period)})));
  }
  final party = a.party;
  if (party != null && !a.ignored.contains('party')) {
    final raw = party.raw;
    final String text;
    if (a.partyKind == 'supplier') {
      text = tr('المورد: {p0}', {'p0': raw});
    } else if (a.partyKind == 'customer') {
      text = tr('العميل: {p0}', {'p0': raw});
    } else {
      text = tr('الطرف: {p0}', {'p0': raw});
    }
    out.add(AssistantActionChip('party', text));
  }
  final account = a.account;
  if (account != null && !a.ignored.contains('account')) {
    out.add(AssistantActionChip(
        'account', tr('الحساب: {p0}', {'p0': account.raw})));
  }
  final product = a.product;
  if (product != null && !a.ignored.contains('product')) {
    out.add(AssistantActionChip(
        'product', tr('الصنف: {p0}', {'p0': product.raw})));
  }
  return out;
}

String _ignoredName(String key) {
  if (key == 'period') return tr('الفترة');
  if (key == 'party') return tr('الطرف');
  if (key == 'account') return tr('الحساب');
  if (key == 'product') return tr('الصنف');
  return key;
}

/// ما فُهم ولا يدعمه الهدف (يُذكر صراحةً)، أو `null`.
String? assistantIgnoredNote(AssistantAction a) {
  if (a.ignored.isEmpty) return null;
  final names = a.ignored.map(_ignoredName).join('، ');
  return tr('فُهم ولم يُطبَّق في هذه الشاشة: {p0}', {'p0': names});
}

/// المدخلُ نوعُ (ب): مدخلٌ في مركز التقارير (`reportId` غيرُ فارغ).
bool assistantActionIsReportEntry(AssistantAction a) =>
    (a.reportId ?? '').isNotEmpty;

/// ممنوحٌ **بلا شرط**: عينُ ما يفحصه `ensurePermission` قبل سؤال المسؤول
/// (المشروطُ `cond:` ممنوحٌ لكنّه يستدعي موافقةَ مدير، والمساعدُ لا يجوز أن
/// يصير طريقاً لموافقةٍ لم يقصدها المستخدم).
bool assistantHasUnconditional(List<String> perms, String code) =>
    !PermissionCodes.isConditionalIn(perms, code) &&
    hasPermissionWithAdminBypass(perms, code);

/// رسالةُ منعِ الإجراء لنقص الصلاحية غيرِ المشروطة، أو `null` إن جاز الفتح.
String? assistantActionBlockMessage(AssistantAction a, List<String> perms) {
  final code = a.requiresPermission;
  if (code == null || code.isEmpty) return null;
  if (assistantHasUnconditional(perms, code)) return null;
  final name = PermissionRegistry.byLegacyCode(code)?.nameAr;
  if (name == null || name.isEmpty) {
    return tr('تحتاج صلاحية — يمنحها مدير النظام.');
  }
  return tr('تحتاج صلاحية «{p0}» — يمنحها مدير النظام.', {'p0': name});
}

/// «فُتح كشف حساب العميل · الفترة: …» (إشعارُ اللوحة بعد الفتح).
String assistantOpenedNotice(AssistantAction a) {
  var base = a.label;
  final colon = base.indexOf(':');
  if (colon > 0) base = base.substring(0, colon);
  base = base.trim();
  if (base.startsWith('افتح ')) base = base.substring(5).trim();
  final parts = <String>[tr('فُتح {p0}', {'p0': base})];
  for (final c in assistantActionChips(a)) {
    parts.add(c.text);
  }
  return parts.join(' · ');
}
