// عددُ الأعمدة الظاهرة في بطاقة المكتبة.
//
// ⚠️ كان العدُّ يجمع أعلامَ `show*` الثمانيةَ القديمة، بينما الراسمُ يقرأ
// `columns_json` ولا يلتفت لتلك الأعلام إن وُجد. فصارت البطاقةُ تعدُّ غيرَ ما
// يُطبع، وتغيّر رقمُها عند أوّل حفظٍ من المحرّر (الكاتبُ يسوّي الأعلامَ مع
// الأعمدة) بلا أيّ تغييرٍ على الورق. الآن العدُّ هو أعمدةُ الراسم **الظاهرة**
// نفسُها.

import '../../domain/printing/template_document.dart';
import '../../services/printing/template_render_pipeline.dart';
import '../database/database.dart';

/// عددُ الأعمدة الظاهرة التي يطبعها [s]؛ صفرٌ بلا إعداداتِ جدول.
int visibleColumnCountOf(InvoiceTableSetting? s) {
  if (s == null) return 0;
  final table = TemplateRenderPipeline.buildTable(
    s,
    const PaperSpec(widthMm: 210, heightMm: 297, margins: MarginsMm.all(0)),
  );
  return table?.visibleColumns.length ?? 0;
}
