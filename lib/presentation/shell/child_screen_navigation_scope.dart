import 'package:flutter/widgets.dart';

class ChildScreenNavigationScope extends InheritedWidget {
  final VoidCallback? onBack;

  /// TABS-2 — انتهى عملُ الشاشة الفرعيّة (أُغلق نموذجُها بأيّ سبب) فتحلّ
  /// قائمتُها محلَّها. `null` خارجَ شريط التابات (الويب) فيبقى السلوكُ كما هو.
  final VoidCallback? onFinished;

  const ChildScreenNavigationScope({
    super.key,
    required this.onBack,
    this.onFinished,
    required super.child,
  });

  static ChildScreenNavigationScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ChildScreenNavigationScope>();

  @override
  bool updateShouldNotify(ChildScreenNavigationScope oldWidget) =>
      onBack != oldWidget.onBack || onFinished != oldWidget.onFinished;
}
