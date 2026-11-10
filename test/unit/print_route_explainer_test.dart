// «اختبار الحسم» — what WOULD print for a document + printer, and why.
//
// Pure scenarios (explicit binding / default chain / PDF printer / roll printer
// / no printer / no template) plus a cross-check against the REAL
// `preferSheetTemplate` so the explainer cannot drift from the print path.

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/printing/print_decision.dart';
import 'package:picpos_erp/services/printing/print_route_explainer.dart';
import 'package:picpos_erp/services/printing/print_target.dart';
import 'package:picpos_erp/services/printing/template_resolver.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

import '../scenarios/scenario_world.dart';

const _pdf = 'Microsoft Print to PDF';

RouteTemplate _t(
  int id,
  String name, {
  required String type,
  required String category,
  double width = 210,
  double? height,
  bool isDefault = false,
  bool isActive = true,
}) => RouteTemplate(
  id: id,
  name: name,
  type: type,
  category: category,
  paperWidth: width,
  paperHeight: height,
  isDefault: isDefault,
  isActive: isActive,
);

BindingRule _bind(
  String doc,
  int templateId, {
  int? printerId,
  String? locale = 'ar',
}) => BindingRule(
  templateId: templateId,
  documentType: doc,
  printerId: printerId,
  locale: locale,
);

void main() {
  // sales_return: (thermal, sales_return) — narrow roll + an A4 twin.
  final roll = _t(
    1,
    'إيصال مرتجع 80mm',
    type: 'thermal',
    category: 'sales_return',
    width: 80,
    isDefault: true,
  );
  final a4 = _t(
    2,
    'إيصال مرتجع A4',
    type: 'a4',
    category: 'sales_return',
    height: 297,
  );

  group('pure scenarios', () {
    test(
      'explicit binding on a PDF printer: bound roll is kept & paginated',
      () {
        final r = explainPrintRoute(
          documentType: 'sales_return',
          templates: [roll, a4],
          bindings: [_bind('sales_return', 1)],
          printerName: _pdf,
          printerWidthMm: 80,
        );
        expect(r.level, 3);
        expect(r.explicit, isTrue);
        expect(r.verdict, RouteVerdict.paginatedBound);
        expect(r.used!.id, 1);
        expect(r.target.isSheet, isTrue);
        expect(r.lines.first, contains('رابطة صريحة'));
        expect(r.lines.first, contains(roll.name));
        expect(r.lines.any((l) => l.contains('الرابطة الصريحة تغلب')), isTrue);
      },
    );

    test('default chain on a PDF printer: roll is swapped for the A4 twin', () {
      final r = explainPrintRoute(
        documentType: 'sales_return',
        templates: [roll, a4],
        bindings: const [],
        printerName: _pdf,
        printerWidthMm: 80,
      );
      expect(r.level, 6);
      expect(r.explicit, isFalse);
      expect(r.verdict, RouteVerdict.swappedForSheet);
      expect(r.resolved!.id, 1);
      expect(r.used!.id, 2);
      expect(r.lines.first, contains('لا رابطة صريحة'));
      expect(r.lines.last, contains(a4.name));
    });

    test('default chain, PDF printer, no A4 twin: roll stays, paginated', () {
      final r = explainPrintRoute(
        documentType: 'sales_return',
        templates: [roll],
        bindings: const [],
        printerName: _pdf,
      );
      expect(r.verdict, RouteVerdict.paginatedFallback);
      expect(r.used!.id, 1);
    });

    test('an inactive A4 twin is never a swap target', () {
      final r = explainPrintRoute(
        documentType: 'sales_return',
        templates: [
          roll,
          _t(2, 'x', type: 'a4', category: 'sales_return', isActive: false),
        ],
        bindings: const [],
        printerName: _pdf,
      );
      expect(r.verdict, RouteVerdict.paginatedFallback);
    });

    test('real 80mm roll printer: printed as is, roll target', () {
      final r = explainPrintRoute(
        documentType: 'sales_return',
        templates: [roll, a4],
        bindings: [_bind('sales_return', 1)],
        printerName: 'XP-80C Receipt',
        printerWidthMm: 80,
      );
      expect(r.target.isSheet, isFalse);
      expect(r.verdict, RouteVerdict.asIs);
      expect(r.used!.id, 1);
      expect(r.lines.any((l) => l.contains('لفّة')), isTrue);
    });

    test('no printer chosen: dialog; narrow template declares a roll', () {
      final r = explainPrintRoute(
        documentType: 'sales_return',
        templates: [roll, a4],
        bindings: const [],
      );
      expect(r.target.isSheet, isFalse);
      expect(r.verdict, RouteVerdict.asIs);
    });

    test('A4 template on a PDF printer: as is (nothing to swap)', () {
      final r = explainPrintRoute(
        documentType: 'sales_return',
        templates: [roll, a4],
        bindings: [_bind('sales_return', 2)],
        printerName: _pdf,
      );
      expect(r.verdict, RouteVerdict.asIs);
      expect(r.used!.id, 2);
    });

    test('a per-printer binding (level 1) only wins for that printer', () {
      final bindings = [_bind('sales_return', 2, printerId: 7)];
      final onSeven = explainPrintRoute(
        documentType: 'sales_return',
        templates: [roll, a4],
        bindings: bindings,
        printerId: 7,
        printerName: _pdf,
      );
      expect(onSeven.level, 1);
      expect(onSeven.resolved!.id, 2);
      final onOther = explainPrintRoute(
        documentType: 'sales_return',
        templates: [roll, a4],
        bindings: bindings,
        printerId: 8,
        printerName: _pdf,
      );
      expect(onOther.level, 6);
      expect(onOther.resolved!.id, 1);
    });

    test(
      'no template at all: built-in design, and unwired types are flagged',
      () {
        final r = explainPrintRoute(
          documentType: 'quotation',
          templates: const [],
          bindings: const [],
          printerName: _pdf,
        );
        expect(r.verdict, RouteVerdict.builtIn);
        expect(r.level, 7);
        expect(r.resolved, isNull);
        expect(r.wired, isFalse);
        expect(r.lines.any((l) => l.contains('لا يمرّ على القوالب')), isTrue);
      },
    );

    test('receipt category is never swapped on a sheet (as in printing)', () {
      final receipt = _t(
        5,
        'ثرمال إيصال 80mm',
        type: 'thermal',
        category: 'receipt',
        width: 80,
        isDefault: true,
      );
      final r = explainPrintRoute(
        documentType: 'sales_receipt',
        templates: [
          receipt,
          _t(6, 'ثرمال إيصال A4', type: 'a4', category: 'receipt'),
        ],
        bindings: const [],
        printerName: _pdf,
      );
      expect(r.verdict, RouteVerdict.asIs);
      expect(r.used!.id, 5);
    });
  });

  group('cross-check against the real preferSheetTemplate', () {
    late ScenarioWorld w;
    setUp(() async => w = await ScenarioWorld.create());
    tearDown(() async {
      PrintDecisions.clear();
      await w.dispose();
    });

    Future<void> expectSameAsPrinting({
      required String printerName,
      required double printerWidth,
      int? bindTemplateId,
    }) async {
      final db = w.db;
      final printerId = await db.insertPrinter(
        name: printerName,
        paperWidthMm: printerWidth,
      );
      if (bindTemplateId != null) {
        await db.activateBinding(
          documentType: 'sales_return',
          templateId: bindTemplateId,
          locale: 'ar',
        );
      }

      // — the real print path —
      final res = await db.resolveTemplateFor(
        documentType: 'sales_return',
        category: 'sales_return',
        paperType: 'thermal',
        locale: 'ar',
        printerId: printerId,
      );
      final data = (await db.getTemplateWithData(res.templateId!))!;
      final target = classifyPrintTarget(
        systemName: printerName,
        profileName: printerName,
        profileWidthMm: printerWidth,
        templateWidthMm: data.template.paperWidth,
      );
      PrintDecisions.clear();
      final real = await TemplatedInvoiceService.debugPreferSheetTemplate(
        db,
        data,
        target,
        res.level,
      );
      final realKind = PrintDecisions.last?.kind;

      // — the explainer, from the same rows —
      final templates = [
        for (final t in await db.getAllTemplates())
          RouteTemplate(
            id: t.id,
            name: t.name,
            type: t.type,
            category: t.templateCategory,
            paperWidth: t.paperWidth,
            paperHeight: t.paperHeight,
            isDefault: t.isDefault,
            isActive: t.isActive,
          ),
      ];
      final bindings = [
        for (final b in await db.getAllBindings())
          BindingRule(
            templateId: b.templateId,
            documentType: b.documentType,
            branchId: b.branchId,
            printerId: b.printerId,
            locale: b.locale,
            copies: b.copies,
            directPrint: b.directPrint,
            priority: b.priority,
          ),
      ];
      final e = explainPrintRoute(
        documentType: 'sales_return',
        templates: templates,
        bindings: bindings,
        printerName: printerName,
        printerWidthMm: printerWidth,
        printerId: printerId,
      );

      expect(e.level, res.level);
      expect(e.resolved!.id, res.templateId);
      expect(e.used!.id, real.template.id, reason: 'template that prints');
      expect(
        switch (e.verdict) {
          RouteVerdict.paginatedBound => PrintDecisionKind.paginatedBound,
          RouteVerdict.swappedForSheet => PrintDecisionKind.swappedForSheet,
          RouteVerdict.paginatedFallback => PrintDecisionKind.paginatedFallback,
          _ => null,
        },
        realKind,
        reason: 'decision kind',
      );
    }

    test('default chain on PDF: same swap as printing', () async {
      await w.db.seedDefaultTemplates();
      await expectSameAsPrinting(printerName: _pdf, printerWidth: 80);
    });

    test(
      'explicit binding on PDF: same keep-and-paginate as printing',
      () async {
        await w.db.seedDefaultTemplates();
        final thermal = (await w.db.getAllTemplates()).firstWhere(
          (t) => t.templateCategory == 'sales_return' && t.paperWidth <= 100,
        );
        await expectSameAsPrinting(
          printerName: _pdf,
          printerWidth: 80,
          bindTemplateId: thermal.id,
        );
      },
    );

    test('real roll printer: nothing decided, same as printing', () async {
      await w.db.seedDefaultTemplates();
      await expectSameAsPrinting(printerName: 'XP-80C', printerWidth: 80);
    });
  });
}
