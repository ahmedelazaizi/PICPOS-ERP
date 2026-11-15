import 'package:flutter/material.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

/// سطرا الفاتورة الثانويّان في قائمة المشتريات: رقم فاتورة المورد (إن وُجد)
/// ثمّ اسم المخزن. الألوان تأتي من المستدعي (لون الخفوت المشتق من الثيم).
class PurchaseInvoiceSubLines extends StatelessWidget {
  const PurchaseInvoiceSubLines({
    super.key,
    required this.supplierRef,
    required this.whName,
    required this.muted,
  });

  final String? supplierRef;
  final String whName;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final ref = (supplierRef ?? '').trim();
    Widget line(String text, double size) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w600,
        color: muted,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (ref.isNotEmpty) line('${tr('رقم فاتورة المورد')}: $ref', 10),
        line(whName, 11),
      ],
    );
  }
}