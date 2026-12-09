import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter/foundation.dart' show immutable;
import 'package:picpos_assistant/picpos_assistant.dart';

/// تعبئةٌ مسبقةٌ تحملها شاشةٌ هدفٌ حين يفتحها المساعد (دراسة §3.6).
///
/// نوعٌ في التطبيق لا في الحزمة: الحزمةُ تصف الوجهةَ بنصٍّ وتواريخ، والمضيفُ
/// يحوّلها إلى هذا النوع، والشاشةُ هي التي تبحث وتعرض بصلاحيات المستخدم.
/// كلُّ حقلٍ اختياريٌّ؛ ولا شاشةَ تَعتمد عليه إلا حين يوجد.
@immutable
class ScreenPrefill {
  const ScreenPrefill({
    this.range,
    this.asOf,
    this.partyQuery,
    this.partyKind,
    this.accountQuery,
    this.productQuery,
    this.tab,
    this.source = 'assistant',
  });

  /// المدى المطلوب (بدايةُ يوم البداية ← 23:59:59 من يوم النهاية).
  final DateTimeRange? range;
  final DateTime? asOf;

  /// نصُّ الطرف **كما كتبه المستخدم** (لا اسمٌ مُطبَّع).
  final String? partyQuery;

  /// `customer` أو `supplier`.
  final String? partyKind;
  final String? accountQuery;
  final String? productQuery;
  final String? tab;
  final String source;

  /// لا شيءَ يُعبَّأ: الشاشةُ تُفتح على افتراضها بلا طلبٍ مسبق.
  bool get isEmpty =>
      range == null &&
      asOf == null &&
      partyQuery == null &&
      accountQuery == null &&
      productQuery == null &&
      tab == null;

  /// يحوّل وصفَ توجيهِ المحرّك إلى تعبئة. `AssistantPeriodKind.asOf` ⇒ `asOf`
  /// لا `range`.
  factory ScreenPrefill.fromAction(AssistantAction action) {
    final p = action.period;
    final isAsOf = p?.kind == AssistantPeriodKind.asOf;
    return ScreenPrefill(
      range: (p == null || isAsOf)
          ? null
          : DateTimeRange(start: p.from, end: p.to),
      asOf: isAsOf ? p!.to : null,
      partyQuery: _clean(action.party?.raw),
      partyKind: action.partyKind,
      accountQuery: _clean(action.account?.raw),
      productQuery: _clean(action.product?.raw),
      tab: action.tab,
    );
  }

  static String? _clean(String? s) {
    final t = s?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }
}
