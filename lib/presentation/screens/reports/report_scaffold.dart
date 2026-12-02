// إطارُ شاشة تقرير — واحدٌ لكلتا الهويّتَين.
//
// ═══ لماذا دالّةٌ واحدةٌ لا فرعٌ في كلّ شاشة ═══
//
// ثماني عشرةَ شاشةَ تقريرٍ تبني كلٌّ منها `Scaffold(appBar: AppBar(...))`
// بيدها، والأربعُ عشرةَ منها بنفس الشكل حرفاً بحرف: عنوانٌ، وأرضيّةُ العلامة،
// ومقدّمةٌ بيضاء، وارتفاعٌ صفر، وأزرارٌ على الطرف. فتفريعُ كلٍّ على حدةٍ ثماني
// عشرةَ نسخةً تنحرف بأوّل تعديلٍ في الهويّة — وهو عينُ ما بُني
// `PicPosScreenScaffold` ليمنعه.
//
// ⚠️ **وشاشةُ الضرائب خارجَ هذا الإطار عمداً**: شريطُها يحمل **منتقيَ مركز
// تكلفةٍ داخلَ الـ`AppBar`** وزرَّ رجوعٍ صريحاً (‏Spec 057). ومنتقٍ داخلَ
// الترويسة في تصميم PicPos مكانُه شريطُ المرشِّحات لا الترويسة، فنقلُه قرارٌ
// يُتَّخذ لا تفصيلُ تنسيق.
import 'package:flutter/material.dart';

import '../../picpos_shell/picpos_screen_scaffold.dart';

/// يبني إطارَ الشاشة: ترويسةُ PicPos الموحّدة.
///
/// [actions] تُوضع في طرف الترويسة. و[appBarLeading] و[appBarBottom]
/// و[brandedAppBar] بلا أثر بعد طيّ فرع `AppBar` القديم (يحذفها ع-3 مع
/// مستدعيها).
Widget reportScaffold({
  required BuildContext context,
  required String title,
  required Widget body,
  String? subtitle,
  IconData? icon,
  List<Widget> actions = const [],
  Widget? subHeader,
  PreferredSizeWidget? appBarBottom,
  Widget? appBarLeading,
  bool brandedAppBar = true,
}) {
  return PicPosScreenScaffold(
    title: title,
    subtitle: subtitle,
    icon: icon,
    headerActions: actions,
    // تبويباتُ التصميم — شريطٌ تحت الترويسة لا `bottom` على `AppBar`.
    subHeader: subHeader,
    // ⚠️ **بلا حشو**: شريطُ المرشِّحات أوّلُ ما في جسم التقرير، وهو في
    //    التصميم ممتدٌّ من حافّةٍ إلى حافّةٍ بحشوه الخاصّ. وحشوُ الإطار
    //    الافتراضيُّ كان سيُدخله عن الحافّتَين فيُقرأ بطاقةً لا شريطاً.
    bodyPadding: EdgeInsets.zero,
    body: body,
  );
}
