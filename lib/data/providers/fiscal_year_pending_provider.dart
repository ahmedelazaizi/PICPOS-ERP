// تنبيهاتُ السنوات «بانتظار التفعيل» (FYA-D / د7) عبر مزوِّدٍ في طبقة المزوِّدات:
// حوارُ البوابة في الواجهة لا يستورد lib/data/database/** مباشرةً (حارس
// presentation_db_import_guard_test)، فيقرأها من هنا.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fiscal_activation/fy_pending.dart';
import '../database/fiscal_year_pending.dart';
import 'providers.dart';

/// السنواتُ المعلَّقة وأيامُها المتبقية (قائمةٌ فارغةٌ إن لم توجد).
final fiscalYearPendingNoticesProvider =
    FutureProvider.autoDispose<List<FyPendingNotice>>((ref) async {
  return ref.read(databaseProvider).pendingFiscalYearNotices();
});
