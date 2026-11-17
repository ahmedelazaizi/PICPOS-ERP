import 'package:flutter/material.dart';

/// Rejections remain readable in full without displacing the payment controls.
class SaleMessageViewport extends StatelessWidget {
  const SaleMessageViewport({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxHeight: 80),
    child: SingleChildScrollView(child: child),
  );
}
