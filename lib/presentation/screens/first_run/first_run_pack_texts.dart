// أسماءُ «نوع النظام» في أول تشغيل ومراجعته وشريطه — مصدرٌ واحد. النوعُ ليس
// إصداراً: في «لايت» لا ذكرَ للمحاسبة ولا للنظام الكامل، وتمثّل `pos` التجزئةَ؛
// وفي «الكاملة» تبقى الخياراتُ كلُّها.
import '../../../core/edition/effective_edition.dart';
import '../../../core/i18n/tr.dart';
import '../../../domain/models/first_run/first_run_packs.dart';

/// البطاقاتُ المعروضةُ بالترتيب.
List<FirstRunPack> firstRunVisiblePacks() => [
  for (final p in FirstRunPack.values)
    if (!(EffectiveEdition.isLite && p == FirstRunPack.business)) p,
];

/// البطاقةُ التي تمثّل [p] المحفوظةَ في المسودّة.
FirstRunPack firstRunShownPack(FirstRunPack p) =>
    EffectiveEdition.isLite && p == FirstRunPack.business
    ? FirstRunPack.pos
    : p;

String firstRunPackTitle(FirstRunPack p) => switch (firstRunShownPack(p)) {
  FirstRunPack.pos =>
    EffectiveEdition.isLite ? tr('تجزئة / سوبرماركت') : tr('نقطة بيع فقط'),
  FirstRunPack.business => tr('تجزئة / سوبرماركت'),
  FirstRunPack.restaurant => tr('مطعم'),
  FirstRunPack.cafe => tr('كافيه'),
  FirstRunPack.full => tr('شامل'),
};

String firstRunPackSubtitle(FirstRunPack p) => switch (firstRunShownPack(p)) {
  FirstRunPack.pos =>
    EffectiveEdition.isLite
        ? tr('البيع والمخزون والصناديق والتقارير.')
        : tr('البيع والصناديق والتقارير الأساسية.'),
  FirstRunPack.business => tr('بيع ومحاسبة ومستودعات لمتجر متكامل.'),
  FirstRunPack.restaurant => tr('طاولات أو سفري وتوصيل، مع المطبخ.'),
  FirstRunPack.cafe => tr('طلبات سريعة مع المطبخ، بطاولات أو بدونها.'),
  FirstRunPack.full =>
    EffectiveEdition.isLite
        ? tr('المطعم مع كل وظائف التجزئة.')
        : tr('كل الأقسام المتاحة في النظام.'),
};
