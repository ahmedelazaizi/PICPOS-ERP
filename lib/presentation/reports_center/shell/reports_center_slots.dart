import 'package:flutter/material.dart';

import '../../picpos_shell/picpos_header_actions.dart';
import '../grid/report_grid.dart';
import 'report_session.dart';

/// ما تضيفه بقية وحدات المركز إلى الهيكل. الغائب لا يُرسم له مدخل، فلا زر بلا
/// عمل.
class ReportsCenterSlots {
  const ReportsCenterSlots({
    this.links = const [],
    this.resultActions = const [],
    this.views = const [],
    this.favorites,
    this.onOpenDocument,
    this.onFindDocument,
    this.selectsRows = false,
  });

  /// نهاية ترويسة المركز: المفضلة، الأخيرة، المجدولة، لوحة الإدارة.
  final List<PicPosHeaderAction> links;

  /// فوق النتائج: حفظ العرض، تصدير، طباعة، مشاركة. الحارس في كل إجراء.
  final List<PicPosHeaderAction> resultActions;

  /// عروض أخرى للنتيجة نفسها بجانب الجدول: رسم، مقارنة.
  final List<ReportsCenterView> views;
  final ReportFavorites? favorites;

  /// يفتح مستنداً من الجدول. من دونه رقم المستند نص لا رابط.
  final ValueChanged<ReportDocumentRef>? onOpenDocument;

  /// يبحث عن مستند برقمه من خانة البحث في القائمة، لا من تقرير مفتوح.
  final ValueChanged<String>? onFindDocument;

  /// عمود اختيار الصفوف، حين يوجد ما يعمل على المختار منها.
  final bool selectsRows;
}

class ReportsCenterView {
  const ReportsCenterView({
    required this.id,
    required this.label,
    required this.builder,
    this.appliesTo,
  });

  final String id;
  final String label;
  final WidgetBuilder builder;

  /// هل يصح العرض على التقرير المفتوح؟ `null` = كل تقرير.
  final bool Function(ReportSession session)? appliesTo;
}

/// مفضلة المستخدم الحالي.
class ReportFavorites {
  const ReportFavorites({required this.ids, required this.onToggle});

  final Set<String> ids;
  final ValueChanged<String> onToggle;
}
