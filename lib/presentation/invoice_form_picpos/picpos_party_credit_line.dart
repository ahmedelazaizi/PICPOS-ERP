// سطرُ تفاصيل الطرف تحت اسمه في ترويسة فاتورة PicPos + مؤشّرُ الحدّ الائتمانيّ
// «الحدّ / الرصيد / المتاح» (عميلٌ في المبيعات، ومورّدٌ في مشتريات الآجل).
//
// نقيٌّ بلا مزوّدات (النموذجُ يُختبَر بلا ProviderScope): الحدُّ والرصيدُ يأتيان
// من `PicPosPartyOption`. و«الرصيد» المعروض = رصيدُ الطرف + الجزءُ الآجل من
// الفاتورة الجارية (دلالةُ `enforceCreditLimit`).
import 'package:flutter/material.dart';

import '../../domain/models/credit_limit_status.dart';
import '../shared_widgets/credit_limit_indicator.dart';

class PicPosPartyMetaLine extends StatelessWidget {
  const PicPosPartyMetaLine({
    super.key,
    required this.meta,
    required this.creditLimit,
    required this.partyBalance,
    required this.pendingCredit,
    required this.muted,
    this.isCashParty = false,
  });

  final String meta;
  final double creditLimit;
  final double partyBalance;

  /// الجزءُ الآجل من الفاتورة الجارية (الصافي − المدفوع الآن).
  final double pendingCredit;
  final Color muted;
  final bool isCashParty;

  @override
  Widget build(BuildContext context) {
    // سطرٌ واحدٌ: الترويسةُ ثابتةُ الارتفاع (٣ أسطر) فلا مكانَ لرابعٍ.
    final indicator = isCashParty
        ? null
        : CreditLimitIndicator(
            compact: true,
            status: CreditLimitStatus.compute(
              limit: creditLimit,
              balance: partyBalance,
              pendingCredit: pendingCredit,
            ),
          );
    return Row(
      children: [
        if (indicator != null) Flexible(flex: 3, child: indicator),
        if (indicator != null && meta.isNotEmpty) const SizedBox(width: 6),
        if (meta.isNotEmpty)
          Flexible(
            flex: 2,
            child: Text(
              meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: muted,
              ),
            ),
          ),
      ],
    );
  }
}