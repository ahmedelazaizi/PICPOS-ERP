import 'package:flutter/widgets.dart';

/// TABS-2 — صفحةُ مسارِ نموذج الفاتورة لا تُبنى من جديدٍ أثناء إغلاقها.
///
/// الملّاحُ يعيد بناءَ صفحات مساراته مع كلّ إعادة بناءٍ للقشرة، **حتى أثناء
/// حركة الخروج**؛ والشاشةُ الفرعيّةُ التي فتحت النموذجَ تُهدَم فورَ إغلاقه،
/// فبانٍ يقرأ `ref` الخاصَّ بها يرمي. والمفتوحُ يُبنى كما كان بلا تغيير.
RoutePageBuilder kept(RoutePageBuilder build) {
  Widget? last;
  return (context, animation, secondary) =>
      animation.status == AnimationStatus.reverse && last != null
          ? last!
          : last = build(context, animation, secondary);
}
