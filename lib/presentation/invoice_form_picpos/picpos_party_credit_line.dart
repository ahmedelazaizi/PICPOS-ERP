// سطرُ تفاصيل الطرف تحت اسمه في ترويسة فاتورة PicPos + مؤشّرُ الحدّ الائتمانيّ
// «الحدّ / الرصيد / المتاح» (عميلٌ في المبيعات، ومورّدٌ في مشتريات الآجل).
//
// نقيٌّ بلا مزوّدات (النموذجُ يُختبَر بلا ProviderScope): الحدُّ والرصيدُ يأتيان
// من `PicPosPartyOption`. و«الرصيد» المعروض = رصيدُ الطرف + الجزءُ الآجل من
// الفاتورة الجارية (دلالةُ `enforceCreditLimit`).
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/design_system/type_scale.dart';
import '../../domain/models/credit_limit_status.dart';
import '../shared_widgets/credit_limit_indicator.dart';

class PicPosPartyMetaLine extends StatelessWidget {
  const PicPosPartyMetaLine({
    super.key,
    required this.creditLimit,
    required this.partyBalance,
    required this.pendingCredit,
    this.isCashParty = false,
  });

  final double creditLimit;
  final double partyBalance;

  /// الجزءُ الآجل من الفاتورة الجارية (الصافي − المدفوع الآن).
  final double pendingCredit;
  final bool isCashParty;

  @override
  Widget build(BuildContext context) {
    // سطرٌ واحدٌ: الترويسةُ ثابتةُ الارتفاع (٣ أسطر) فلا مكانَ لرابعٍ.
    final indicator = isCashParty
        ? null
        : CreditLimitIndicator(
            compact: true,
            // عمودُ المستند ضيّقٌ: الأرقامُ سطرين بدل أن يُقتطَع «المتاح».
            maxLines: 2,
            status: CreditLimitStatus.compute(
              limit: creditLimit,
              balance: partyBalance,
              pendingCredit: pendingCredit,
            ),
          );
    return Row(children: [if (indicator != null) Flexible(child: indicator)]);
  }
}

/// رقمُ موبايل الطرف بأيقونةٍ — كاملٌ غيرُ مقصوصٍ بخطٍّ مقروء (≥ ١٢).
///
/// كان نصُّ التفاصيل يأخذ حصّةً مقصوصةً بعد مؤشّر الائتمان؛ فصار للهاتف
/// موضعٌ لا يزاحمه المؤشّر (سطرُ العنوان فوق الاسم).
class PicPosPartyPhone extends StatelessWidget {
  const PicPosPartyPhone({super.key, required this.phone, required this.color});

  final String phone;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(PhosphorIconsBold.phone, size: IconScale.micro, color: color),
        const SizedBox(width: 4),
        Text(
          phone,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            fontSize: FontScale.caption,
            // سطرُ العنوان فوق الاسم ثابتُ الارتفاع: لا يطول بخطٍّ أكبر.
            height: 1.1,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }
}