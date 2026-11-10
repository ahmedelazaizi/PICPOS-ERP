/// يعرض للمستخدم ملاحظةَ قرارِ الطباعة (استُبدل القالب / قُسّم على ورقات)
/// عند عودة `await print…` مباشرةً — مرّةً واحدةً ثم يمسحها.
///
/// نقطةٌ واحدةٌ تناديها كلُّ نقاط الطباعة؛ لا تُحجب الواجهةُ (AppToast).
library;

import 'package:flutter/widgets.dart';

import '../../core/widgets/app_toast.dart';
import '../../services/printing/print_decision.dart';

/// ينادى بعد `await print…`: إن وُجدت [PrintDecisions.last] عُرضت رسالتُها
/// toast غيرَ حاجب ثم [PrintDecisions.clear]؛ وإلا لا شيء.
void showPrintDecisionIfAny(BuildContext context) {
  final note = PrintDecisions.last;
  if (note == null) return;
  PrintDecisions.clear();
  if (!context.mounted) return;
  AppToast.show(context, note.message, type: ToastType.info);
}
