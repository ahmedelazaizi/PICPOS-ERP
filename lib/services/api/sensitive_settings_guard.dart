// SEC-1 (ن-14): المجموعات الحسّاسة في `POST /api/settings`.
//
// كان المدخلُ صلاحيةً عامّةً واحدة (`settings_edit`): من يملكها وحدها يغيّر
// نسبةَ الضريبة وشمولَها، والعملة، وسياسةَ البيع بالسالب، وسقفَ الخصم،
// والتقريب، وسياسةَ الحدّ الائتماني. وهذه مفاتيحُ يقرؤها الخادمُ عند كلّ بيع،
// فتغييرُها فعلٌ ماليٌّ مستقلٌّ بصلاحيته.
//
// القاعدة (على نمط `zero_cost_policy` القائم):
//   * كلُّ مجموعةٍ لها رمزٌ **قائم** (لا رمزَ جديد) يُشترط **منحاً غير مشروط**؛
//   * الفحصُ للمفتاح الذي **تغيّرت** قيمتُه فقط: إعادةُ إرسال القيمة الحالية
//     (دفعُ إعداداتٍ جماعيّ) لا تتطلّب شيئاً؛
//   * غيرُ المأذون يُحجب ويُذكر في `blocked` ويُدقَّق، ولا يُرفض الطلبُ كلُّه؛
//   * المأذونُ يُدقَّق بالقيمتين قبل/بعد.
import '../../core/config/einvoice_obligation_gate.dart'
    show kEInvoiceObligationSettingKeys;
import '../../core/permissions/permission_codes.dart';
import '../../data/database/database.dart';
import '../../data/database/permission_grant_mode.dart';
import '../scale_access_guard.dart';
import '../sync/strategies/setting_sync_strategy.dart'
    show isServerSecretSettingKey;

/// مجموعةُ مفاتيح حسّاسة ورمزُها القائم.
class SensitiveSettingGroup {
  const SensitiveSettingGroup(
    this.name,
    this.permission,
    this.keys, {
    this.companyScope = false,
  });

  /// يشترط نطاقَ الشركة كلِّها (لا فرعاً واحداً) إضافةً إلى الرمز.
  final bool companyScope;

  /// اسمٌ ثابتٌ يظهر في سطر التدقيق (`tax`، `currency`، ...).
  final String name;

  /// الرمزُ القائم المطلوب منحاً غير مشروط.
  final String permission;
  final Set<String> keys;
}

/// المجموعاتُ الحسّاسة. كلُّ مفتاحٍ هنا له قارئٌ يؤثّر في المال أو المخزون.
const List<SensitiveSettingGroup> kSensitiveSettingGroups = [
  // النسبةُ الافتراضيّة وشمولُ السعر للضريبة: `server_totals_guard`،
  // `server_invoice_math`، `cloud_master_exporter`.
  SensitiveSettingGroup('tax', PermissionCodes.settingsTax, {
    'pos_default_tax_rate',
    'tax_rate',
    'prices_include_tax',
  }),
  // عملةُ النظام: `einvoice_master_switch`.
  SensitiveSettingGroup('currency', PermissionCodes.settingsCurrency, {
    'system_currency',
  }),
  // سياسةُ البيع: البيعُ بالسالب ونقصُ المخزون (`stock_shortage_policy_service`،
  // `inventory_dao`)، سقفُ الخصم اليدويّ (`server_price_discount_guard`)،
  // التقريب (`sales_transaction_orchestrator`)، طريقةُ الدفع الافتراضيّة
  // (`quick_sale_policy`)، حدودُ فرق الوردية (`m1_shift_variance_policy`)،
  // مرتجعُ بلا فاتورة (`sales_mutations_dao`، `no_invoice_return_policy`).
  SensitiveSettingGroup('sale_policy', PermissionCodes.settingsPosEdit, {
    'enable_negative_sales',
    'stock_shortage_policy',
    'stock_shortage_policy_per_branch',
    'stock_shortage_policy_per_terminal',
    'pos_manual_discount_cap',
    'pos_total_rounding',
    'pos_default_payment_method',
    'pos_shift_diff_threshold',
    'pos_shift_critical_threshold',
    'pos_shift_variance_threshold',
    'pos_no_invoice_return_cap',
    'pos_no_invoice_return_require_sold',
  }),
  // سياسةُ الحدّ الائتماني: `credit_limit_guard`.
  SensitiveSettingGroup('credit_policy', PermissionCodes.settingsPosEdit, {
    'credit_limit_policy',
    'supplier_credit_limit_policy',
  }),
  // LITE-2b: حالةُ «ملزم بالفوترة الإلكترونية؟» (توثيقٌ فقط): بيانُ شركةٍ
  // يقرؤه `einvoiceObligationProvider`؛ يُحرَّر بصلاحية بيانات الشركة القائمة.
  SensitiveSettingGroup(
    'einvoice_obligation',
    PermissionCodes.settingsCompany,
    {...kEInvoiceObligationSettingKeys},
  ),
  // SEC-3 (ق-10): بادئاتُ باركود الميزان إعدادُ شركةٍ يقرؤه كلُّ بيعٍ بالوزن؛
  // لا يعدّله إلا حاملُ `settings_scale` بنطاق الشركة كلِّها (لا فرعٍ واحد).
  SensitiveSettingGroup(
    'scale_barcode',
    PermissionCodes.settingsScale,
    {...ScaleAccessGuard.prefixKeys},
    companyScope: true,
  ),
];

/// المجموعةُ التي ينتمي إليها [key]، أو `null` لمفتاحٍ غير حسّاس.
SensitiveSettingGroup? sensitiveSettingGroupOf(String key) {
  for (final g in kSensitiveSettingGroups) {
    if (g.keys.contains(key)) return g;
  }
  return null;
}

final RegExp _secretLike = RegExp(
  r'(password|passwd|secret|token|api_key|private_key|_pin$|_key$)',
  caseSensitive: false,
);

/// قيمةُ المفتاح كما تُكتب في التدقيق: الأسرارُ تُخفى ولا تُسجَّل.
String? maskSettingAuditValue(String key, String? value) {
  if (value == null) return null;
  if (isServerSecretSettingKey(key) || _secretLike.hasMatch(key)) return '***';
  return value;
}

/// هل تغيّرت القيمة؟ `16` و`16.0` قيمةٌ واحدة (دفعٌ جماعيٌّ بصيغةٍ أخرى).
bool settingValueChanged(String? stored, String incoming) {
  if (stored == incoming) return false;
  if (stored == null) return true;
  final a = double.tryParse(stored.trim());
  final b = double.tryParse(incoming.trim());
  if (a != null && b != null) return a != b;
  return stored.trim() != incoming.trim();
}

/// تغييرٌ واحدٌ لمفتاحٍ حسّاس.
class SensitiveSettingChange {
  const SensitiveSettingChange(this.key, this.group, this.oldValue, this.newValue);
  final String key;
  final SensitiveSettingGroup group;
  final String? oldValue;
  final String newValue;
}

/// نتيجةُ الفرز: ما حُجب (بلا الرمز) وما يُطبَّق (بالرمز).
class SensitiveSettingsVerdict {
  const SensitiveSettingsVerdict(this.denied, this.applied);
  final List<SensitiveSettingChange> denied;
  final List<SensitiveSettingChange> applied;

  /// مفتاح محجوب → الرمزُ الناقص (يُعاد للعميل ليعرف السبب).
  Map<String, String> get deniedPermissions => {
        for (final d in denied) d.key: d.group.permission,
      };
}

/// يفرز المفاتيحَ الحسّاسة في [allowed] ويحذف منها ما لا يُؤذَن به.
///
/// يُسجَّل المحجوبُ في التدقيق فوراً (المحاولةُ وقعت ولو فشل الحفظ بعدها).
/// والمأذونُ يُسجَّل بـ[auditAppliedSensitiveSettings] **بعد** الحفظ.
Future<SensitiveSettingsVerdict> screenSensitiveSettings(
  AppDatabase db,
  int? userId,
  Map<String, String> allowed,
) async {
  final denied = <SensitiveSettingChange>[];
  final applied = <SensitiveSettingChange>[];
  for (final group in kSensitiveSettingGroups) {
    final changed = <SensitiveSettingChange>[];
    for (final key in group.keys) {
      final incoming = allowed[key];
      if (incoming == null) continue;
      final stored = await db.getSettingValue(key);
      if (!settingValueChanged(stored, incoming)) continue;
      changed.add(SensitiveSettingChange(key, group, stored, incoming));
    }
    if (changed.isEmpty) continue;
    // المنحُ المشروطُ لا يغيّر إعداداً حسّاساً بلا موافقة (كسياسة التكلفة).
    final granted = userId != null &&
        await db.userHasUnconditionalPermission(userId, group.permission) &&
        (!group.companyScope ||
            await ScaleAccessGuard.hasCompanyScope(db, userId));
    if (granted) {
      applied.addAll(changed);
    } else {
      for (final c in changed) {
        allowed.remove(c.key);
      }
      denied.addAll(changed);
    }
  }
  if (denied.isNotEmpty) {
    await _audit(db, userId, denied, action: 'settings_change_denied');
  }
  return SensitiveSettingsVerdict(denied, applied);
}

/// سطرُ تدقيقٍ بالقيمتين لكلّ مفتاحٍ حسّاسٍ طُبِّق تغييرُه.
Future<void> auditAppliedSensitiveSettings(
  AppDatabase db,
  int? userId,
  SensitiveSettingsVerdict verdict,
) async {
  if (verdict.applied.isEmpty) return;
  await _audit(db, userId, verdict.applied, action: 'settings_change');
}

Future<void> _audit(
  AppDatabase db,
  int? userId,
  List<SensitiveSettingChange> changes, {
  required String action,
}) async {
  final user = userId == null
      ? null
      : await (db.select(db.users)..where((u) => u.id.equals(userId)))
          .getSingleOrNull();
  final denied = action == 'settings_change_denied';
  for (final c in changes) {
    await db.logActivity(
      userId: userId,
      userName: user?.displayName ?? 'user#$userId',
      action: action,
      entityType: 'settings',
      description: denied
          ? 'رفض تغيير إعداد حسّاس: ${c.key} (المجموعة ${c.group.name}، '
              'الصلاحية المطلوبة ${c.group.permission})'
          : 'تغيير إعداد حسّاس: ${c.key} (المجموعة ${c.group.name})',
      oldValue: maskSettingAuditValue(c.key, c.oldValue),
      newValue: maskSettingAuditValue(c.key, c.newValue),
    );
  }
}
