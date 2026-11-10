// «لون القالب» في المحرّر: يطبّق اللونَ فوراً على المستند (المعاينة بالبيانات
// تعرضه حيّاً)، وكلُّ ما يُجرَّب داخل النافذة خطوةُ تراجعٍ واحدة.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/tr.dart';
import '../../../data/providers/template_editor_providers.dart';
import '../../../domain/printing/template_theme.dart';
import '../../picpos_shell/template_theme_picker.dart';
import 'editor_panel_parts.dart';
import 'editor_theme_hint.dart';

/// ثيمُ الحراريّ الافتراضيّ حين لا ثيمَ مخزَّناً: حبرٌ داكنٌ وتدرّجٌ رماديّ.
const _thermalBase = TemplateTheme(accent: '#111827', accentSoft: '#F3F4F6');

/// زرُّ شريط الأدوات — يظهر لقالبٍ يحمل أدوارَ ثيمٍ فقط.
class EditorThemeButton extends ConsumerWidget {
  const EditorThemeButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => EditorChip(
    icon: Icons.palette_outlined,
    label: tr('لون القالب'),
    on: ref.watch(templateEditorProvider)?.document.theme != null,
    onTap: () => showEditorThemeDialog(context, ref),
  );
}

Future<void> showEditorThemeDialog(BuildContext context, WidgetRef ref) async {
  final editor = ref.read(templateEditorProvider.notifier);
  editor.beginInteractiveEdit();
  try {
    await showDialog<void>(
      context: context,
      builder: (_) => const _ThemeDialog(),
    );
  } finally {
    editor.commitInteractiveEdit();
  }
}

class _ThemeDialog extends ConsumerWidget {
  const _ThemeDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(templateEditorProvider);
    if (state == null) return const SizedBox.shrink();
    final editor = ref.read(templateEditorProvider.notifier);
    final document = state.document;
    final theme = document.theme;
    final thermal = document.paper.isContinuous;

    void apply(TemplateTheme next) {
      editor.setTheme(next);
      // الكانفاس في التحرير إطاراتٌ بلا ألوان؛ المعاينةُ تعرض اللونَ حيّاً.
      if (!state.previewMode) {
        editor.togglePreview();
        showThemePreviewHintOnce(context, ref);
      }
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(tr('لون القالب')),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                TemplateThemePicker(
                  accent: theme?.accent,
                  thermal: thermal,
                  grayscale: theme?.grayscale ?? false,
                  onAccent: (hex) {
                    if (hex == null) return;
                    apply(
                      TemplateTheme.fromAccent(
                        hex,
                        grayscale: theme?.grayscale ?? false,
                      ),
                    );
                  },
                  onGrayscale: (gray) =>
                      apply((theme ?? _thermalBase).copyWith(grayscale: gray)),
                ),
                const SizedBox(height: 12),
                _Sample(theme: theme ?? TemplateTheme.fallback),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            key: const Key('theme-close'),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('إغلاق')),
          ),
        ],
      ),
    );
  }
}

Color _c(String hex) =>
    Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));

/// شريطٌ وبطاقةٌ بألوان الثيم المحلولة — ما يراه المستخدمُ قبل الإغلاق.
class _Sample extends StatelessWidget {
  const _Sample({required this.theme});

  final TemplateTheme theme;

  @override
  Widget build(BuildContext context) {
    final bar = theme.resolve('@accent', fill: true)!;
    final ink = theme.resolve('@accentText')!;
    final soft = theme.resolve('@accentSoft')!;
    final accentInk = theme.resolve('@accent')!;
    return Row(
      key: const Key('theme-sample'),
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(10),
            color: _c(bar),
            child: Text(
              tr('فاتورة'),
              style: TextStyle(color: _c(ink), fontWeight: FontWeight.w800),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(10),
            color: _c(soft),
            child: Text(
              tr('الإجمالي'),
              style: TextStyle(
                color: _c(accentInk),
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
