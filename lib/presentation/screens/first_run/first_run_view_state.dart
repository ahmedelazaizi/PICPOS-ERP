// حالةُ العرض للمعالج — **عرضٌ فقط ولا تُحفظ في المسودّة**: فهرسُ الصفحة الفرعيّة
// داخل الخطوة الحاليّة. يعود إلى 0 عند تبدّل الخطوة، وعند الاستئناف يبدأ من
// الصفحة الفرعيّة الأولى للخطوة المحفوظة. لا أثر له على العقد (المسودّة والكاتب).
//
// الإطارُ يقبل أيَّ عددٍ من الصفحات الفرعيّة لكلّ خطوة؛ والعددُ الافتراضيّ 1
// (القائمةُ الفرعيّةُ فارغة). تُدخل المهمّتان T3/T4 صفحاتَهما بتعبئة
// [firstRunSubPageTitles] لخطوتَي «الشركة» و«مستخدمو المقر».
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/first_run/first_run_path.dart';
import '../../../domain/models/first_run/first_run_steps.dart';

/// عناوينُ الصفحات الفرعيّة لـ[step] في [path]. فارغةٌ ⇒ صفحةٌ واحدةٌ بلا قائمةٍ
/// فرعيّة في الشريط الجانبيّ.
List<String> firstRunSubPageTitles(FirstRunStep step, FirstRunPath path) =>
    const <String>[];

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
