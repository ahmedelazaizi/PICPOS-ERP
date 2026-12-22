// حالةُ العرض للمعالج — **عرضٌ فقط ولا تُحفظ في المسودّة**: فهرسُ الصفحة الفرعيّة
// داخل الخطوة الحاليّة. يعود إلى 0 عند تبدّل الخطوة، وعند الاستئناف يبدأ من
// الصفحة الفرعيّة الأولى للخطوة المحفوظة. لا أثر له على العقد (المسودّة والكاتب).
//
// الصفحاتُ الفرعيّة (تقسيمُ عرضٍ فقط؛ الخطواتُ الستّ كما هي في `stepsFor`):
//   • الشركة (مستقل/مقرّ): «المنشأة والباقة» (المقرّ: «المنشأة والفروع») ثم
//     «العملة والضريبة».
//   • المستخدمون (مقرّ فقط): «المسؤول وكلمة المطوّر» ثم «مستخدمو الفروع
//     والأوفلاين». المستقلُّ صفحةٌ واحدة.
//   وما عدا ذلك صفحةٌ واحدةٌ بقائمةٍ فرعيّةٍ فارغة.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/tr.dart';
import '../../../domain/models/first_run/first_run_path.dart';
import '../../../domain/models/first_run/first_run_steps.dart';
import '../../../domain/models/first_run/first_run_validation.dart';

/// عناوينُ الصفحات الفرعيّة لـ[step] في [path]. فارغةٌ ⇒ صفحةٌ واحدةٌ بلا قائمةٍ
/// فرعيّة في الشريط الجانبيّ.
List<String> firstRunSubPageTitles(FirstRunStep step, FirstRunPath path) {
  final hq = path == FirstRunPath.hq;
  final local = hq || path == FirstRunPath.standalone;
  return switch (step) {
    FirstRunStep.company when local => [
        hq ? tr('المنشأة والفروع') : tr('المنشأة والباقة'),
        tr('العملة والضريبة'),
      ],
    FirstRunStep.users when hq => [
        tr('المسؤول وكلمة المطوّر'),
        tr('مستخدمو الفروع والأوفلاين'),
      ],
    _ => const <String>[],
  };
}

/// عددُ صفحات [step] (≥ 1).
int firstRunSubPageCount(FirstRunStep step, FirstRunPath path) {
  final n = firstRunSubPageTitles(step, path).length;
  return n < 1 ? 1 : n;
}

class FirstRunSubPage extends Notifier<int> {
  @override
  int build() => 0;

  /// يضبط الفهرس (يُقصّ إلى ≥ 0؛ الحدُّ الأعلى بيد مَن يعرف عددَ الصفحات).
  void select(int index) => state = index < 0 ? 0 : index;

  void reset() => state = 0;
}

/// فهرسُ الصفحة الفرعيّة الحاليّة داخل الخطوة (عرضٌ فقط).
final firstRunSubPageProvider =
    NotifierProvider<FirstRunSubPage, int>(FirstRunSubPage.new);

/// سببُ منعِ «التالي» داخل الخطوة (صفحةٌ فرعيّةٌ غيرُ أخيرة): عرضٌ فقط ولا يمسّ
/// حالةَ المتحكّم. يُمسح مع أيّ تعديلٍ وعند تبدّل الصفحة.
class FirstRunSubPageIssue extends Notifier<FirstRunIssue?> {
  @override
  FirstRunIssue? build() => null;

  void show(FirstRunIssue issue) => state = issue;

  void clear() {
    if (state != null) state = null;
  }
}

final firstRunSubPageIssueProvider =
    NotifierProvider<FirstRunSubPageIssue, FirstRunIssue?>(
  FirstRunSubPageIssue.new,
);
