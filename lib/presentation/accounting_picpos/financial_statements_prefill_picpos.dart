part of 'financial_statements_picpos_screen.dart';

/// تعبئةُ المساعد المسبقة للقوائم المالية وميزان المراجعة (دراسة التوجيه §3.6،
/// النوعُ «أ»): التبويبُ والفترةُ فقط. بلا تعبئةٍ لا يُستدعى شيءٌ من هذا الملف.
/// منقولٌ عن الشاشة الأمّ لأنها عند سقف `file_size_ratchet`.

/// تعبئةُ أيِّ `ScreenId` تخصّ هذا العرض: الميزانُ وحدَه شاشةٌ مستقلّةٌ (73)،
/// وما سواه القوائمُ (62).
ScreenId _fsPrefillId(FinancialStatementsView view) =>
    view == FinancialStatementsView.trialBalance
        ? ScreenId.trialBalance
        : ScreenId.financialStatements;

/// الفتحةُ الثابتةُ (`slot`) لاسم تبويب المساعد، أو `null` لاسمٍ مجهول.
int? _prefillSlotFor(String? tab) => switch (tab) {
      'trialBalance' => 0,
      'incomeStatement' => 1,
      'balanceSheet' => 2,
      'cashFlows' => 3,
      'receivablesAging' => 4,
      _ => null,
    };

/// ⚠️ lazy tab يحفظ جسمَه بعد أوّل بناءٍ فلا يرى مدىً غُيِّر بعدها؛ فكلُّ تعبئةٍ تزيد
/// هذا العدّادَ ليُعاد بناءُ الأجسام (مفتاحُ التبويب الكسول). بلا تعبئةٍ يبقى 0
/// فلا يتغيّر سلوكُ الشاشة.
int _fsEpoch = 0;

extension _FinancialStatementsPrefill on _FinancialStatementsPicPosScreenState {
  /// يُستدعى داخل `setState` (المُستهلِكُ يلفّه). التبويبُ المطلوبُ غيرُ
  /// المعروض في هذا العرض (ميزانٌ وحدَه) يُهمَل ويبقى المعروض.
  void _fsApply(ScreenPrefill p) {
    final range = p.range;
    final asOf = p.asOf;
    if (range != null) {
      _fromDate = DateRangeFilter.normalizeStart(range.start);
      _toDate = DateRangeFilter.normalizeEnd(range.end);
    } else if (asOf != null) {
      // الميزانيةُ وتقادمُ الذمم يُقرآن من نهاية المدى وحدَها؛ والبدايةُ لا
      // تتجاوزها.
      _toDate = DateRangeFilter.normalizeEnd(asOf);
      if (_fromDate.isAfter(_toDate)) {
        _fromDate = DateRangeFilter.normalizeStart(
            DateTime(_toDate.year, _toDate.month, 1));
      }
    }
    final slot = _prefillSlotFor(p.tab);
    if (slot != null) {
      final at = _tabs.indexWhere((t) => t.slot == slot);
      if (at >= 0) _tabController.index = at;
    }
    _refreshKey++;
    _fsEpoch++;
  }
}
