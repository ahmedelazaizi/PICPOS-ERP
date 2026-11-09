import '../../domain/entities/shift_closing_snapshot.dart';
import '../../domain/models/receipt_qr_decision.dart';
import '../../domain/printing/condition_evaluator.dart';
import '../../domain/printing/inline_print_tokens.dart';
import '../../domain/printing/party_statement_snapshot.dart';
import '../../domain/printing/print_values.dart';
import '../../domain/printing/template_document.dart';

/// يجمع محتوى العناصر وتبعيّات شروطها مع إبقاء الحقل المجهول غائباً.
Map<String, String> buildTemplateValues(
  TemplateDocument document,
  PrintPayload payload, {
  PartyStatementSnapshot? statement,
  ShiftClosingSnapshot? shift,
  ReceiptQr? receiptQr,
}) {
  final bindings = <String, String>{};
  String? resolve(String key) =>
      (shift == null
          ? null
          : resolveShiftClosingValue(key, shift, decimals: payload.decimals)) ??
      (statement == null
          ? null
          : resolvePartyStatementValue(
              key,
              statement,
              decimals: payload.decimals,
            )) ??
      resolveKnownContentValue(key, payload);
  String? resolveElementValue(String key) => switch (key) {
    'qr_code' =>
      receiptQr?.kind == ReceiptQrKind.none
          ? ''
          : receiptQr?.payload ?? payload.invoiceNumber,
    'barcode' => payload.invoiceNumber,
    _ => resolve(key),
  };
  for (final element in document.bands.expand((band) => band.elements)) {
    final dependency = conditionField(element.condition);
    if (dependency != null) {
      final resolved = resolveElementValue(dependency);
      if (resolved != null) bindings[dependency] = resolved;
    }
    for (final label in [element.labelAr, element.labelEn]) {
      for (final match in inlinePrintTokenPattern.allMatches(label ?? '')) {
        final key = match[1]!;
        bindings[key] = resolve(key) ?? '';
      }
    }
    final key = element.contentKey;
    if (key.isEmpty) continue;
    bindings[key] = resolveElementValue(key) ?? '';
  }
  return bindings;
}

List<List<String>> buildTemplateRows(
  List<Map<String, dynamic>> items,
  TableSpec? table,
  int decimals,
) {
  if (table == null) return const [];
  final cols = table.visibleColumns;
  final rows = <List<String>>[];
  for (var i = 0; i < items.length; i++) {
    final item = items[i];
    rows.add([for (final c in cols) _itemCell(c, item, i, decimals)]);
  }
  return rows;
}

String _itemCell(
  TableColumn c,
  Map<String, dynamic> item,
  int index,
  int decimals,
) {
  double num0(String k) => (item[k] as num?)?.toDouble() ?? 0;
  String fmt(double v, {bool money = false}) =>
      v.toStringAsFixed(money ? decimals : c.decimals);
  switch (c.key) {
    case 'index':
      return '${index + 1}';
    case 'name':
    case 'product':
      // الملاحظةُ تلحق الاسمَ كما في المسار القديم. وإسقاطُها ليس تفصيلاً
      // تجميليّاً: «بدون ثلج» و«زيادة صوص» تعليماتُ تحضيرٍ يقرؤها المطبخُ
      // من الورقة — وقياسُ الهجرة أظهر ضياعَها في **كلِّ** قالبٍ فيه جدول.
      final name = item['name'] as String? ?? '';
      final note = (item['note'] as String?)?.trim() ?? '';
      return note.isEmpty ? name : '$name\n$note';
    case 'code':
      return item['code'] as String? ?? '';
    // ⚠️ الباركودُ **ليس** الكود: كانا يشتركان في هذه الحالة، فعمودُ
    // الباركود كان يطبع كودَ الصنف. لم يظهر لأنّ العمودَين لم يُشعلا
    // معاً قطُّ — ويظهر لحظةَ يفعل المستخدمُ ذلك.
    case 'barcode':
      return item['barcode'] as String? ?? '';
    case 'quantity':
      // ⚠️ بمنازل العمود لا بالاختصار إلى صحيح.
      //
      // كان هنا «الكميّةُ الصحيحةُ تُكتب ٢ لا ٢٫٠٠» — وهو تحسينٌ معقولٌ في
      // ذاته، لكنّ المسارَ القديم يكتب `2.00`. فكان كلُّ قالبٍ فيه جدولٌ
      // يخرج بعد الهجرة بكميّاتٍ مختلفةِ الشكل عمّا اعتاده المالك. وقاعدةُ
      // الهجرة: **يطبع بعدها نفسَ ما كان يطبعه**، لا ما نراه أجمل.
      return fmt(num0('quantity'));
    case 'price':
      return fmt(num0('price'), money: true);
    case 'discount':
      return fmt(num0('discount'), money: true);
    case 'tax':
      return fmt(num0('tax'), money: true);
    case 'total':
      return fmt(num0('total'), money: true);
    case 'note':
      return item['note'] as String? ?? '';
    default:
      final v = item[c.key];
      if (v == null) return '';
      if (v is num) return v.toDouble().toStringAsFixed(c.decimals);
      return '$v';
  }
}
