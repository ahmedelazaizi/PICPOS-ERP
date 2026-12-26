import 'package:flutter/material.dart';

import '../../core/theme/picpos_theme.dart';

/// يرسم ما تحته بالتصميم القديم — ملاحظةُ الشركة ١: «شاشة البيع السريع:
/// اعتماد التصميم القديم بدون أي تعديل».
///
/// يُلَفّ به **من الخارج** (كتالوجُ الشاشات ومواضعُ فتح شاشة الطلب) لا من داخل
/// الشاشة: حوارُ `showDialog(context: …)` يلتقط ثيمَ السياق الذي فُتح منه،
/// فيرث القديمَ ما دام سياقُ الشاشة تحت هذا الغلاف.
///
/// والحارسُ: `test/widget/design_b/quick_sale_classic_golden_test.dart`.
class QuickSaleClassicScope extends StatefulWidget {
  const QuickSaleClassicScope({super.key, required this.child});

  final Widget child;

  @override
  State<QuickSaleClassicScope> createState() => _QuickSaleClassicScopeState();
}

class _QuickSaleClassicScopeState extends State<QuickSaleClassicScope> {
  // نسخةٌ واحدةٌ لكلّ وضع: `ThemeData` جديدةٌ مع كلّ بناءٍ تُعيد بناءَ الشاشة كلِّها.
  late final ThemeData _light = PicPosTheme.classicLightTheme;
  late final ThemeData _dark = PicPosTheme.classicDarkTheme;

  @override
  Widget build(BuildContext context) => AnimatedTheme(
    data: Theme.of(context).brightness == Brightness.dark ? _dark : _light,
    child: widget.child,
  );
}