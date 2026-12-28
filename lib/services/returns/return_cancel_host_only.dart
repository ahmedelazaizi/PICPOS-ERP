// إلغاءُ المرتجع وعكسُه يُجريان على الجهاز الرئيسي وحدَه: القيدُ والخزنةُ ومخزونُ
// المرتجع مكتوبةٌ هناك، والجهازُ الفرعيُّ لا يحمل منها إلا نسخة.
import '../../core/i18n/tr.dart';
import '../../data/database/sync_interceptor.dart';
import '../../domain/models/return_reversal_request.dart';

/// رسالةُ الرفض على جهازٍ فرعي؛ `null` على الرئيسي والمستقلّ.
String? returnCancelRefusal() => SyncInterceptor.isClientMode
    ? tr('المرتجع يُلغى من الجهاز الرئيسي. لم يتغيّر شيء.')
    : null;

/// يرمي [ReturnReversalException] على جهازٍ فرعي، قبل أيّ كتابة.
void requireHostForReturnCancel() {
  final refusal = returnCancelRefusal();
  if (refusal != null) throw ReturnReversalException(refusal);
}