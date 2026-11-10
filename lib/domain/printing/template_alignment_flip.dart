// عكسُ محاذاة القالب (يمين ⇄ يسار) — تعديلٌ خالصٌ على [TemplateDocument].
//
// لإصلاح قوالبَ حُفظت من المحرّر قبل إصلاح كاتب الحفظ الذي كان يقلب المحاذاة
// عند كلِّ حفظ. نيّةُ المالك الأصليّة لا تُستنتج من البيانات، فالقلبُ يدويٌّ
// بإذنه. `start` ⇄ `end` ؛ و`center` يبقى. وتطبيقُه مرّتين هويّة.
//
// نقيّ: لا `package:flutter` ولا قاعدةَ بيانات.
library;

import 'template_document.dart';

TextAlignSpec _flipText(TextAlignSpec a) => switch (a) {
  TextAlignSpec.start => TextAlignSpec.end,
  TextAlignSpec.end => TextAlignSpec.start,
  TextAlignSpec.center => TextAlignSpec.center,
};

ColumnAlign _flipColumn(ColumnAlign a) => switch (a) {
  ColumnAlign.start => ColumnAlign.end,
  ColumnAlign.end => ColumnAlign.start,
  ColumnAlign.center => ColumnAlign.center,
};

/// يعكس محاذاةَ نصِّ كلِّ عنصرٍ (في كلِّ النطاقات، ظاهراً أو مخفيّاً) ومحاذاةَ
/// كلِّ عمودٍ في الجدول (الرأسُ والبيانات يشتركان محاذاةَ العمود).
///
/// لا يمسّ شيئاً آخر: الورق، المواضع، الثيم، أعلامَ الجدول وأنماطَه.
TemplateDocument flipDocumentAlignment(TemplateDocument doc) {
  final table = doc.table;
  return doc.copyWith(
    bands: [
      for (final band in doc.bands)
        band.copyWith(
          elements: [
            for (final e in band.elements)
              e.copyWith(align: _flipText(e.align)),
          ],
        ),
    ],
    table: table?.copyWith(
      columns: [
        for (final c in table.columns) c.copyWith(align: _flipColumn(c.align)),
      ],
    ),
  );
}
