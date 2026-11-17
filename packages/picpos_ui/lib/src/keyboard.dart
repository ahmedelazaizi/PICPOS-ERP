import 'package:flutter/widgets.dart';

extension PicPosKeyboard on BuildContext {
  bool get picposKeyboardOpen => MediaQuery.viewInsetsOf(this).bottom > 0;
}
