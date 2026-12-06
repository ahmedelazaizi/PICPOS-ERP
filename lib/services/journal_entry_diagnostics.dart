export '../core/utils/accounting_post_failure.dart';
export '../core/utils/sale_settlement_kind.dart';
// WP3a: database.dart يستورد هذا الملفَّ (لا هامش بايتات فيه لسطر استيراد
// جديد — سقف الحجم)، فنمرّر منه نداءَ تدقيق أغراض الحسابات عند الإقلاع.
export '../data/database/account_purposes/account_purpose_audit_service.dart'
    show logAccountPurposeAuditAtStartup;
// شاشة ربط الحسابات تعرض نتيجة التدقيق؛ وطبقة العرض لا تستورد data/database
// مباشرةً (حارس D4-001) فتمرّ الرموزُ العامة من هنا.
export '../data/database/account_purposes/account_purpose_audit.dart'
    show
        AccountPurposeAudit,
        AccountPurposeAuditReport,
        AccountPurposeFinding,
        AccountPurposeIssue,
        AccountPurposeSource;
// حارس التسوية وتعريف فرق الرصيد الموحَّد: أجزاء database.dart (الإقلاع، verifyAccountBalancesIntegrity)
// تستدعيهما من هنا لأن database.dart بلا هامش لسطر import جديد.
export 'balance_reconciliation_service.dart'
    show
        LedgerBalanceDrift,
        findLedgerBalanceDrift,
        ledgerBalancesDiffer,
        runBalanceReconciliationGuard;

/// Cluster 025 / Issue 1 (revised by Spec 139) — surface the last rounding
/// residual from `createJournalEntry` so callers (POS checkout, voucher
/// dialogs) can show a brief "تمت تسوية فروقات تقريب 0.00X" toast without
/// changing the DAO's `int` return type. Last-write-wins; the value is reset
/// to 0 at the start of each `createJournalEntry` invocation.
class JournalEntryDiagnostics {
  JournalEntryDiagnostics._();

  /// ح-5 (ج): always 0 — the writer no longer books any residual to
  /// rounding_difference; an unbalanced entry is rejected with the
  /// "المدين لا يساوي الدائن" exception (dead-lettered by the sync worker).
  /// Kept (not removed) because presentation code still reads it.
  static double lastRoundingAdjustment = 0;

  /// فرقُ تقريب **سياسةِ البيع** (`pos_total_rounding`) في آخر بيعةٍ رُحِّلت
  /// — `total - roundedTotal`، مُرحَّلاً بسطرٍ صريحٍ على `4320` (`cash_rounding`).
  ///
  /// ⚠️ **حقلٌ مستقلٌّ عن [lastRoundingAdjustment] عمداً — ولا يُدمَجان.**
  /// ذاك فتاتُ عائمٍ دون ٠٫٠١ لا يراه أحدٌ ولا يملك المشغّلُ حياله شيئاً؛
  /// وهذا **قرارُ سعرٍ رآه العميلُ على الإيصال** ويبلغ نصفَ جنيهٍ عند خيار
  /// «لأقرب جنيه». وخلطُهما في رسالةٍ واحدةٍ يجعل الكاشيرَ يقرأ تسويةً
  /// حسابيّةً حيث وقع تقريبُ ثمن، أو يتجاهل الاثنين معاً.
  ///
  /// يُصفَّر في مطلع `autoPostCashSale` لا في `createJournalEntry`: قيمتُه
  /// تُكتَب **قبل** بناء القيد، فتصفيرُها هناك كان سيمحوها قبل أن تُقرأ.
  static double lastPolicyRounding = 0;
}
