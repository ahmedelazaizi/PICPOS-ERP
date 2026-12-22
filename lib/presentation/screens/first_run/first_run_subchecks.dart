// تحقّقُ الصفحات الفرعيّة — طبقةُ عرضٍ فوق `validateStep` دون منطقِ domain جديد.
//
// الصفحةُ الأخيرةُ في الخطوة = التحقّقُ الكاملُ للخطوة نفسه. والصفحةُ السابقةُ
// تُحقَّق بـ`validateStep` على **نسخةٍ** من المسودّة تفترض سلامةَ ما في الصفحات
// اللاحقة (عملةٌ وسنةٌ صحيحتان في الشركة، ولا صفوفَ مستخدمين ومدّةُ أوفلاين صحيحةٌ
// في المقرّ) فيبقى ما يخصّ الصفحةَ وحده. المسودّةُ الأصليّةُ لا تُعدَّل.
library;

import '../../../domain/models/first_run/first_run_currency.dart';
import '../../../domain/models/first_run/first_run_draft.dart';
import '../../../domain/models/first_run/first_run_path.dart';
import '../../../domain/models/first_run/first_run_steps.dart';
import '../../../domain/models/first_run/first_run_validation.dart';
import 'first_run_view_state.dart';

/// أوّلُ مشكلةٍ في الصفحة الفرعيّة [index] من [step] أو `null` إن صحّت.
FirstRunIssue? validateSubPage(
  FirstRunStep step,
  FirstRunPath path,
  int index,
  FirstRunDraft draft,
  FirstRunSecrets secrets,
) {
  final last = firstRunSubPageCount(step, path) - 1;
  if (index >= last) return validateStep(step, draft, secrets);
  switch (step) {
    case FirstRunStep.company:
      // الصفحةُ الأولى: المنشأةُ والفروع، بافتراض العملة والسنة صحيحتين.
      return validateStep(
        step,
        draft.copyWith(
          currency: kFirstRunCurrencies.first,
          fiscalYear: 2026,
        ),
        secrets,
      );
    case FirstRunStep.users:
      // الصفحةُ الأولى: المسؤولُ وكلمةُ المطوّر، بلا صفوف مستخدمين ولا أوفلاين.
      return validateStep(
        step,
        draft.copyWith(
          hqUsers: const <FirstRunUserRow>[],
          offlineDays: kFirstRunOfflineDays.first,
        ),
        secrets,
      );
    default:
      return validateStep(step, draft, secrets);
  }
}
