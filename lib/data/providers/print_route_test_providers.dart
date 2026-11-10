// مزوّدُ «اختبار الحسم» — يقرأ نفسَ مصادر شاشة الحسم (المستودعان) ويسلّمها إلى
// [explainPrintRoute] الذي يمشي دوالَّ الطباعة نفسَها. لا طباعةَ ولا كتابة.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/printing/print_route_explainer.dart';
import '../../services/printing/template_resolver.dart';
import 'print_resolution_providers.dart';
import 'providers.dart';

/// المفتاح: نوعُ المستند + الطابعةُ المختارة (`null` ⇒ نافذةُ الطباعة).
typedef PrintRouteQuery = ({String documentType, int? printerId});

final printRouteExplanationProvider = FutureProvider.autoDispose
    .family<PrintRouteExplanation, PrintRouteQuery>((ref, q) async {
      final repo = ref.watch(invoiceTemplatesRepositoryProvider);
      final templates = await repo.getAllTemplates();
      final bindings = await repo.getAllBindings();
      final printers = await ref
          .watch(printersRepositoryProvider)
          .getPrinters();
      final printer = q.printerId == null
          ? null
          : printers.where((p) => p.id == q.printerId).firstOrNull;

      return explainPrintRoute(
        documentType: q.documentType,
        templates: [
          for (final t in templates)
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
        ],
        bindings: [
          for (final r in bindings)
            BindingRule(
              templateId: r.templateId,
              documentType: r.documentType,
              branchId: r.branchId,
              printerId: r.printerId,
              locale: r.locale,
              copies: r.copies,
              directPrint: r.directPrint,
              priority: r.priority,
            ),
        ],
        printerName: printer?.name,
        printerWidthMm: printer?.paperWidthMm,
        printerId: printer?.id,
        branchId: ref.watch(resolutionBranchProvider),
        locale: ref.watch(resolutionLocaleProvider),
        quickSaleTemplateId: await repo.quickSaleTemplateId(q.documentType),
      );
    });
