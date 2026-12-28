// ما يحقّ لمستخدمٍ في التقارير المخصّصة: الملكيّة، التكلفة، الرواتب، الفروع.
// يُطبَّق في المستودع — القِمعِ الذي تمرّ به شاشتا المصمّم — لا في الواجهة.

import 'dart:convert';

class ReportAccess {
  final int userId;
  final bool isAdmin;
  final bool canViewCost;
  final bool canViewPayroll;

  /// null = كلُّ الفروع · {} = لا شيء.
  final Set<int>? allowedBranchIds;

  const ReportAccess({
    required this.userId,
    this.isAdmin = false,
    this.canViewCost = false,
    this.canViewPayroll = false,
    this.allowedBranchIds,
  });

  /// تقاطعُ نطاق المستخدم مع ما طلبته الشاشة؛ الطلبُ لا يوسّع النطاق.
  Set<int>? narrowBranches(Set<int>? requested) {
    final own = allowedBranchIds;
    if (own == null) return requested;
    return requested == null ? own : own.intersection(requested);
  }

  /// يرى تقريرَه والمشتركَ؛ والمديرُ يرى الكلّ.
  bool canSee({required int? ownerId, required bool isShared}) =>
      isAdmin || isShared || ownerId == userId;

  /// لا يحذف إلا ما يملك؛ وتقريرٌ بلا مالكٍ للمدير وحدَه.
  bool canDelete({required int? ownerId}) => isAdmin || ownerId == userId;
}

/// حقولُ تعريف التقرير كما تصل المحرّك. عمودٌ فارغ يعني `SELECT *`.
typedef ReportDefinitionText = ({
  String sourceEntity,
  String columns,
  String? filters,
  String? groupBy,
  String? sortBy,
  String? aggregates,
});

/// هل يقرأ التعريفُ رقمَ تكلفة؟
bool reportReadsCost(ReportDefinitionText r) => _reads(
      r,
      terms: const ['cost'],
      // `cost_center_id` مركزُ تكلفةٍ لا رقمُ تكلفة.
      harmless: 'cost_center',
      wholeRowEntities: const {'products', 'inventory_balances'},
    );

/// هل يقرأ التعريفُ راتباً أو أجراً؟
bool reportReadsPayroll(ReportDefinitionText r) =>
    r.sourceEntity == 'employees' &&
    _reads(
      r,
      terms: const ['salary', 'wage', 'rate'],
      wholeRowEntities: const {'employees'},
    );

bool _reads(
  ReportDefinitionText r, {
  required List<String> terms,
  required Set<String> wholeRowEntities,
  String? harmless,
}) {
  if (wholeRowEntities.contains(r.sourceEntity) &&
      (r.columns.trim().isEmpty || r.columns.contains('*'))) {
    return true;
  }
  var text = [
    r.columns,
    _filterFields(r.filters),
    r.groupBy,
    r.sortBy,
    r.aggregates,
  ].join(' ').toLowerCase();
  if (harmless != null) text = text.replaceAll(harmless, '');
  return terms.any(text.contains);
}

/// أسماءُ حقول الفلتر المهيكل وحدَها (قيمةٌ مثل «Costa» ليست تكلفة)؛ والنصُّ
/// الخامُّ القديم يُفحَص كلُّه.
String _filterFields(String? filters) {
  final raw = filters?.trim() ?? '';
  if (!raw.startsWith('[')) return raw;
  try {
    return (jsonDecode(raw) as List)
        .map((f) => f is Map ? '${f['field']}' : '$f')
        .join(' ');
  } on FormatException {
    return raw;
  }
}
