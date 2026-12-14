// مزوِّدُ قراءة «ملزم بالفوترة الإلكترونية؟» (LITE-2b · البند ٤).
//
// ⚠️ **للقراءة والتوثيق فقط — لا يُستعمل في أيّ إرسال الآن.** حالةُ الالتزام لا
// تُفعّل الفوترةَ ولا تُثبت امتثالاً؛ حكمُ «فعّالة؟» الوحيدُ `einvoiceEffective`
// (`einvoice_gate.dart`). قراءةٌ مباشرةٌ من القاعدة (لا كاشَ متزامن) فلا تحتاج
// مفتاحاً في `preloadKeys`.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/einvoice_obligation_gate.dart';
import '../../services/einvoice_obligation_service.dart';
import 'auth_providers.dart' show authProvider;
import 'inventory_providers.dart' show isClientModeProvider;
import 'providers.dart' show databaseProvider;

/// الحالةُ الحاليّة (الافتراضيّ: غير ملزم).
final einvoiceObligationProvider =
    FutureProvider<EInvoiceObligation>((ref) async {
  return readEInvoiceObligation(ref.watch(databaseProvider));
});

/// دالّةُ الحفظ المربوطةُ بالمستخدم الحاليّ وبحالة الجهاز (عميل/مضيف).
final einvoiceObligationSaverProvider = Provider<
    Future<EInvoiceObligationSaveOutcome> Function(EInvoiceObligation)>((ref) {
  return (value) async {
    final outcome = await saveEInvoiceObligation(
      ref.read(databaseProvider),
      userId: ref.read(authProvider).user?.id,
      isClient: ref.read(isClientModeProvider),
      value: value,
    );
    if (outcome == EInvoiceObligationSaveOutcome.saved) {
      ref.invalidate(einvoiceObligationProvider);
    }
    return outcome;
  };
});
