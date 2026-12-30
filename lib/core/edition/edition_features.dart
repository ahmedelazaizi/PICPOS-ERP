// مزوِّد واحد لمداخل الشاشات المرتبطة بالإصدار: «لايت» تُخفي مداخل المحاسبة.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'effective_edition.dart';

enum EditionFeature {
  accountMapping,
  financialStatements,
  vatLedgerReconciliation,
  fiscalYears,

  /// حقلُ «مركز التكلفة» وفلترُه وعمودُه. المركزُ نفسُه يبقى في الخلفية:
  /// المحرّكُ يختاره من الخزنة ثم الفرع ثم المنطقة ثم «عام».
  costCenters,

  /// اختيارُ حسابٍ من دليل الحسابات أو عرضُه.
  ledgerAccounts,

  /// عرضُ القيود وحالةِ ترحيلها وأدواتِ إصلاحها.
  journals,

  /// مطابقةُ الأرصدة مع الأستاذ.
  ledgerReconciliation,

  /// إعادةُ تقييم العملات (ترحّل قيداً). أسعارُ الصرف نفسُها تبقى.
  fxRevaluation,
}

bool isLiteEdition() => EffectiveEdition.isLite;

/// كلُّ الميزات أعلاه خارج «لايت».
bool editionAllows(EditionFeature feature) => !EffectiveEdition.isLite;

final isLiteEditionProvider = Provider<bool>((ref) => isLiteEdition());