// TemplatedInvoiceService - where the PDF lands (printer + roll/sheet) and the
// roll→sheet template preference.
part of '../templated_invoice_service.dart';

/// الطابعةُ المحسومةُ ووجهتُها — تُحسم **قبل** الرسم لأنّ ارتفاعَ الورقة يغيّر
/// التخطيط نفسَه (انظر `print_target.dart`).
class _OutputRoute {
  const _OutputRoute(this.printer, this.target);

  /// `null` ⇒ حوارُ الطباعة الأصليّ.
  final printing_pkg.Printer? printer;
  final PrintTarget target;
}

/// فئاتُ المستندات التي لها «نسخةُ ورقةٍ مقطوعة» بنفس المعنى. والإيصالُ
/// (`receipt`) خارجَها عمداً: `a4_receipt_voucher` سندُ قبضٍ لا إيصالُ بيع.
const Set<String> _kSheetAlternativeCategories = {
  'invoice',
  'purchase',
  'sales_return',
  'purchase_return',
  'party_statement',
};

abstract final class _TemplatedOutputRoute {
  /// يسجّل القرارَ في سجلّ PRINT ويُصدره للواجهة.
  static void _announce(
    PrintDecisionKind kind,
    String bound,
    String used,
    bool explicit,
    PrintTarget target,
    String why,
  ) {
    unawaited(
      DiagnosticLogger.log(
        DiagnosticLogger.printOut,
        'print decision: bound="$bound" used="$used" on $target — $why',
      ),
    );
    PrintDecisions.publish(
      PrintDecisionNote.of(
        kind: kind,
        boundTemplateName: bound,
        usedTemplateName: used,
        explicitBinding: explicit,
        target: target.toString(),
      ),
    );
  }

  /// الطابعةُ ووجهتُها — الحسمُ نفسُه الذي كان في `_pushToPrinter` مضافاً إليه
  /// التصنيف.
  static Future<_OutputRoute> resolve({
    required AppDatabase db,
    required bool directPrint,
    required String category,
    int? printerId,
    double? templateWidthMm,
  }) async {
    printing_pkg.Printer? printer;
    Printer? profile;
    if (directPrint) {
      final printersRepo = PrintersRepositoryImpl(db);
      profile = printerId == null ? null : await db.getPrinterById(printerId);
      printer = profile != null
          ? await PrinterResolver.resolveByPrinter(profile)
          : category == 'kitchen'
          ? await PrinterResolver.resolveByPurpose(printersRepo, 'kitchen')
          : await PrinterResolver.resolveReceiptPrinter(printersRepo);
      profile ??= await db.getActivePrinterByPurpose(
        category == 'kitchen' ? 'kitchen' : 'pos_receipt',
      );
    }
    final target = classifyPrintTarget(
      systemName: printer?.name,
      systemUrl: printer?.url,
      profileName: profile?.name,
      profileWidthMm: profile?.paperWidthMm,
      templateWidthMm: templateWidthMm,
      viaDialog: printer == null,
    );
    unawaited(
      DiagnosticLogger.log(
        DiagnosticLogger.printOut,
        'output target=$target printer=${printer?.name ?? 'dialog'}',
      ),
    );
    return _OutputRoute(printer, target);
  }

  /// قاعدةُ التوافق: قالبُ لفّةٍ حُسم لورقةٍ مقطوعةٍ ⇒ نسخةُ A4 من **نفس
  /// المستند** إن وُجدت في المكتبة، وإلّا يبقى القالبُ وتقسّمه الطباعةُ ورقاتٍ.
  ///
  /// لا أثرَ لها على الحالات المتطابقة (A4 على A4 · لفّةٌ على لفّة)، ولا على
  /// وجهةٍ غيرِ مؤكَّدة (حوارُ الطباعة) — فمن يطبع لفّةً من الحوار لا يُبدَّل
  /// قالبُه بل تُقسَّم لفّتُه.
  ///
  /// ⚠️ **الرابطةُ الصريحةُ تغلب دائماً**: [bindingLevel] (١..٤) يعني أنّ
  /// المستخدمَ ربط هذا القالبَ بالمستند، فلا يُبدَّل بغيره أبداً — تُقسَّم لفّتُه
  /// على ورقات. والتبديلُ للقالب الآتي من السلسلة الافتراضيّة وحدَها
  /// (`null`/٥..٧) وهو سببُه الأصليّ: لفّةُ ٧٠٠مم على طابعة PDF بورقة A4.
  /// وكلُّ قرارٍ (تبديلٌ أو تقسيم) يُسجَّل ويُصدَر [PrintDecisionNote].
  static Future<InvoiceTemplateWithData> preferSheetTemplate(
    AppDatabase db,
    InvoiceTemplateWithData resolved,
    PrintTarget target, [
    int? bindingLevel,
  ]) async {
    final t = resolved.template;
    final explicit = bindingLevel != null && bindingLevel <= 4;
    PrintDecisions.clear();
    unawaited(
      DiagnosticLogger.log(
        DiagnosticLogger.printOut,
        'print decision: template "${t.name}" (id=${t.id}, '
        '${t.paperWidth}mm) came from '
        '${explicit ? 'explicit binding level $bindingLevel' : 'the default chain'}'
        ' · target=$target',
      ),
    );
    if (!target.isSheet || !target.known) return resolved;
    if (t.paperWidth > narrowPaperMm) return resolved;
    if (explicit) {
      _announce(
        PrintDecisionKind.paginatedBound,
        t.name,
        t.name,
        true,
        target,
        'kept explicit binding level $bindingLevel, paginating across sheets',
      );
      return resolved;
    }
    if (!_kSheetAlternativeCategories.contains(t.templateCategory)) {
      return resolved;
    }

    try {
      final candidates = [
        for (final c in await db.getActiveTemplates())
          if (c.id != t.id &&
              c.templateCategory == t.templateCategory &&
              c.paperWidth >= 190 &&
              c.paperWidth <= 230 &&
              (c.paperHeight == null || c.paperHeight! >= 250))
            c,
      ]..sort((a, b) => a.id.compareTo(b.id));

      final family = t.name.replaceAll(RegExp(r'(80|58)\s?mm'), 'A4');
      final pick =
          candidates.where((c) => c.name == family).firstOrNull ??
          candidates.where((c) => c.isDefault).firstOrNull ??
          candidates.firstOrNull;
      if (pick == null) {
        _announce(
          PrintDecisionKind.paginatedFallback,
          t.name,
          t.name,
          false,
          target,
          'no A4 alternative in category ${t.templateCategory} — '
          'paginating the roll',
        );
        return resolved;
      }
      final data = await db.getTemplateWithData(pick.id);
      if (data == null) return resolved;
      _announce(
        PrintDecisionKind.swappedForSheet,
        t.name,
        pick.name,
        false,
        target,
        'default-chain roll template swapped for A4 "${pick.name}" '
        '(category ${t.templateCategory}) — no explicit binding',
      );
      return data;
    } catch (e) {
      // بحثُ البديل لا يُسقط طباعةً — تبقى اللفّةُ وتُقسَّم.
      debugPrint('[TemplatedInvoice] sheet alternative lookup failed: $e');
      return resolved;
    }
  }
}
