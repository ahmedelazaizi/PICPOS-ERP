// مزوِّد واحد لمداخل الشاشات المرتبطة بالإصدار: «لايت» تُخفي مداخل المحاسبة.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'effective_edition.dart';

enum EditionFeature {
  accountMapping,
  financialStatements,
  vatLedgerReconciliation,
  fiscalYears,
}

bool isLiteEdition() => EffectiveEdition.isLite;

/// كلُّ الميزات أعلاه خارج «لايت».
bool editionAllows(EditionFeature feature) => !EffectiveEdition.isLite;

final isLiteEditionProvider = Provider<bool>((ref) => isLiteEdition());
