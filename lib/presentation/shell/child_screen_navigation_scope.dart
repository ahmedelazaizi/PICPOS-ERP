import 'package:flutter/widgets.dart';

class ChildScreenNavigationScope extends InheritedWidget {
  final VoidCallback? onBack;

  const ChildScreenNavigationScope({
    super.key,
    required this.onBack,
    required super.child,
  });

  static ChildScreenNavigationScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ChildScreenNavigationScope>();

  @override
  bool updateShouldNotify(ChildScreenNavigationScope oldWidget) =>
      onBack != oldWidget.onBack;
}
