// تصحيحُ هندسةِ رأسِ بذرةِ «فاتورة A4» الافتراضيّةِ في القواعد القائمة.
//
// ── العطبُ ────────────────────────────────────────────────────────────────
// البذرةُ مكتوبةٌ بالكود (`_a4DefaultElements`) لا بأصلِ JSON، فلا يصلها
// `kReadyTemplateUpgrades`. ومربّعُ العنوان «فاتورة ضريبية · TAX INVOICE» كان
// عند x=61..139 فيدهس كتلةَ الشركة (x=1..97) في الرأس — الاسمَ الإنجليزيَّ
// والعنوانَ (مقيسٌ على الكانفاس الحيّ، 2026-11-10).
//
// ── القاعدةُ ──────────────────────────────────────────────────────────────
// **لا يُمحى عملُ مستخدم.** لا يُلمس إلّا قالبٌ تطابق بصمةُ عناصره بصمةَ البذرة
// القديمة حرفاً [kLegacyDefaultA4SeedDigest] — أي لم يُحرَّك فيه شيءٌ منذ البذر.
// وعندها يُغيَّر مربّعُ العنوان وحدَه. ما عدا ذلك (حرّك المالكُ عنصراً، غيّر
// خطّاً، أضاف سطراً) يبقى كما هو.
//
// متعادلة: بعد التصحيح تتغيّر البصمةُ فلا يطابق القالبُ البذرةَ القديمة، فيُشغَّل
// كلَّ إقلاعٍ بأمان.

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;

import 'database.dart';

/// بصمةُ عناصر البذرة القديمة (قبل نقل مربّع العنوان).
const String kLegacyDefaultA4SeedDigest =
    '337472901c7c391c637bf445d0825ac910d3e56c9447af41b80e966c81eb3aa5';

/// الهندسةُ المصحَّحةُ لمربّع العنوان (مم داخل نطاق الرأس).
///
/// كتلةُ الشركة تنتهي عند x=97 والشعارُ يبدأ عند 167 ⇒ المتاحُ ٩٩..١٦٥. وبخطّ ١٢
/// يتّسع النصُّ (٢٧ حرفاً ≈ ٥٨مم) في ٦٦مم.
const double kDefaultA4TitleXMm = 99.0;
const double kDefaultA4TitleWMm = 66.0;
const double kDefaultA4TitleFontSize = 12.0;

const String kDefaultA4TemplateName = 'فاتورة A4';
const String kDefaultA4TitleContent = 'فاتورة ضريبية · TAX INVOICE';

/// بصمةُ عناصر قالبٍ: المحتوى والنطاقُ والهندسةُ والنمطُ — مرتّبةً.
String defaultA4ElementsDigest(Iterable<InvoiceTemplateElement> elements) {
  final rows = [
    for (final e in elements)
      [
        e.elementType,
        e.content,
        e.bandId,
        e.xMm,
        e.yMm,
        e.wMm,
        e.hMm,
        e.fontSize,
        e.isBold,
        e.textAlign,
        e.labelAr,
        e.labelEn,
        e.condition,
        e.fontColor,
      ].join('|'),
  ]..sort();
  return sha256.convert(utf8.encode(rows.join('\n'))).toString();
}

extension DefaultA4SeedRepair on AppDatabase {
  /// يُصحِّح مربّعَ العنوان في بذرة «فاتورة A4» التي لم تُعدَّل. يُرجع عددَ ما صُحِّح.
  Future<int> repairDefaultA4HeaderOverlap() async {
    var fixed = 0;
    for (final t in await getAllTemplates()) {
      if (t.name != kDefaultA4TemplateName ||
          t.type != 'a4' ||
          t.templateCategory != 'invoice' ||
          t.layoutVersion != 2) {
        continue;
      }
      final elements = await (select(
        invoiceTemplateElements,
      )..where((e) => e.templateId.equals(t.id))).get();
      if (defaultA4ElementsDigest(elements) != kLegacyDefaultA4SeedDigest) {
        continue;
      }
      final title = elements.firstWhere(
        (e) =>
            e.elementType == 'text' &&
            e.content == kDefaultA4TitleContent &&
            e.bandId == 'header',
      );
      await (update(
        invoiceTemplateElements,
      )..where((e) => e.id.equals(title.id))).write(
        const InvoiceTemplateElementsCompanion(
          xMm: Value(kDefaultA4TitleXMm),
          wMm: Value(kDefaultA4TitleWMm),
          fontSize: Value(kDefaultA4TitleFontSize),
        ),
      );
      fixed++;
    }
    return fixed;
  }
}
