// «عكس محاذاة القالب» — إصلاحٌ بنقرةٍ لقوالبَ حُفظت قبل إصلاح كاتب الحفظ.
//
// مسارٌ في المحرّر (على المستند المفتوح، خطوةُ تراجعٍ واحدة، ثم يحفظ المستخدم)
// ومسارٌ في المكتبة (على القالب المخزَّن عبر الكاتب المُصلَح). كلاهما بعد
// تأكيدٍ يشرح الأثر. التعديلُ نفسُه خالصٌ في `template_alignment_flip.dart`.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../data/providers/repository_providers.dart';
import '../../../data/providers/template_editor_providers.dart';
import '../../../data/providers/template_library_providers.dart';
import '../../../domain/printing/template_alignment_flip.dart';
import '../../../services/printing/template_render_pipeline.dart';
import '../../../services/templated_invoice_service.dart';

String flipAlignmentLabel() => tr('عكس محاذاة القالب');

String flipAlignmentTooltip() => tr(
  'يعكس محاذاة (يمين/يسار) كل عناصر القالب وأعمدة الجدول — لإصلاح قوالب حُفظت قبل الإصلاح',
);

/// يسأل المستخدمَ؛ `true` فقط عند الموافقة الصريحة.
Future<bool> confirmFlipAlignment(
  BuildContext context, {
  required bool storedTemplate,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(tr('عكس محاذاة القالب؟')),
        content: Text(
          storedTemplate
              ? tr(
                  'سيُبدَّل اليمين باليسار واليسار باليمين لكل عناصر القالب وأعمدة الجدول (الوسط لا يتغيّر)، ويُحفظ القالب مباشرةً. للإصلاح فقط بعد قوالبَ حُفظت قبل إصلاح كاتب الحفظ؛ ولا يُنفَّذ مرتين إلا لإعادة الحال.',
                )
              : tr(
                  'سيُبدَّل اليمين باليسار واليسار باليمين لكل عناصر القالب وأعمدة الجدول (الوسط لا يتغيّر). خطوةُ تراجعٍ واحدة، ولا يُحفظ شيءٌ حتى تضغط «حفظ».',
                ),
        ),
        actions: [
          TextButton(
            key: const Key('flip-alignment-cancel'),
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('إلغاء')),
          ),
          FilledButton(
            key: const Key('flip-alignment-confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('عكس المحاذاة')),
          ),
        ],
      ),
    ),
  );
  return ok == true;
}

/// المحرّر: يعكس مستندَ المحرّر الحاليَّ بعد التأكيد (لا يحفظ).
Future<void> editorFlipAlignment(BuildContext context, WidgetRef ref) async {
  if (ref.read(templateEditorProvider) == null) return;
  if (!await confirmFlipAlignment(context, storedTemplate: false)) return;
  ref.read(templateEditorProvider.notifier).flipAlignment();
  if (context.mounted) {
    AppToast.show(
      context,
      tr('عُكست المحاذاة — راجع القالب ثم اضغط «حفظ»'),
      type: ToastType.success,
    );
  }
}

/// المكتبة: يعكس قالباً مخزَّناً دون فتح المحرّر — قراءةٌ ثم قلبٌ ثم حفظٌ عبر
/// الكاتب المُصلَح (نفسُ مسار المحرّر: هجرةٌ ← بناءُ المستند ← حفظ).
Future<void> libraryFlipAlignment(
  BuildContext context,
  WidgetRef ref, {
  required int id,
  required String name,
}) async {
  if (!await confirmFlipAlignment(context, storedTemplate: true)) return;
  try {
    final repo = ref.read(invoiceTemplatesRepositoryProvider);
    await repo.migrateTemplateLayout(id);
    final data = await repo.getTemplateWithData(id);
    if (data == null) throw StateError('template $id not found');
    final doc = TemplateRenderPipeline.buildDocument(
      template: data.template,
      orderedElements: TemplatedInvoiceService.orderElementsForPrint(
        data.elements,
      ),
      tableSettings: data.tableSettings,
    );
    await repo.saveTemplateLayout(
      templateId: id,
      document: flipDocumentAlignment(doc),
    );
    ref.read(templateLibraryRefreshProvider.notifier).bump();
    if (context.mounted) {
      AppToast.show(
        context,
        tr('عُكست محاذاة «{p0}»', {'p0': name}),
        type: ToastType.success,
      );
    }
  } catch (e) {
    if (context.mounted) {
      AppToast.show(
        context,
        tr('تعذّر عكس المحاذاة: {e}', {'e': e}),
        type: ToastType.error,
      );
    }
  }
}
