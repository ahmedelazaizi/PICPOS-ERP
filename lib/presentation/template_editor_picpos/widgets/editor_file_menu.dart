// مجموعةُ «ملف» في شريط أدوات المحرّر: حالةُ الحفظ + قائمة ملف.
// (زرُّ «حفظ» نفسُه في رأس الصفحة، يشاركه Ctrl+S.)
//
// تقع في شريط الأدوات (‏`Wrap`) لا في رأس الصفحة: الرأسُ صفٌّ لا يلتفّ،
// وعلى عرض ١٠٢٤ تفيض أزرارُه. والشريطُ يلتفّ فيبقى كلُّ شيءٍ ظاهراً.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'editor_file_actions.dart';
import 'flip_alignment_flow.dart';

enum _FileAction { saveAs, rename, export, import, flipAlign }

class EditorFileGroup extends ConsumerWidget {
  const EditorFileGroup({super.key, required this.dirty, required this.onSave});

  final bool dirty;

  /// نداءُ الحفظ المشتركُ مع زرّ الرأس وCtrl+S.
  final Future<void> Function() onSave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          dirty ? tr('● غير محفوظ') : tr('✓ محفوظ'),
          key: const Key('editor-save-status'),
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: dirty ? AppColors.warning : AppColors.success,
          ),
        ),
        PopupMenuButton<_FileAction>(
          key: const Key('editor-file-menu'),
          tooltip: tr('ملف: حفظ باسم · إعادة تسمية · تصدير · استيراد'),
          position: PopupMenuPosition.under,
          onSelected: (a) => switch (a) {
            _FileAction.saveAs => editorSaveAs(context, ref),
            _FileAction.rename => editorRename(context, ref),
            _FileAction.export => editorExport(context, ref, onSave: onSave),
            _FileAction.import => editorImport(context, ref, onSave: onSave),
            _FileAction.flipAlign => editorFlipAlignment(context, ref),
          },
          itemBuilder: (_) => [
            _item(
              _FileAction.saveAs,
              'editor-file-save-as',
              PhosphorIconsBold.copy,
              tr('حفظ باسم…'),
            ),
            _item(
              _FileAction.rename,
              'editor-file-rename',
              PhosphorIconsBold.textAa,
              tr('إعادة تسمية…'),
            ),
            const PopupMenuDivider(),
            _item(
              _FileAction.export,
              'editor-file-export',
              PhosphorIconsBold.uploadSimple,
              tr('تصدير…'),
            ),
            _item(
              _FileAction.import,
              'editor-file-import',
              PhosphorIconsBold.downloadSimple,
              tr('استيراد…'),
            ),
            const PopupMenuDivider(),
            PopupMenuItem(
              key: const Key('editor-file-flip-align'),
              value: _FileAction.flipAlign,
              child: Tooltip(
                message: flipAlignmentTooltip(),
                child: Row(
                  children: [
                    const Icon(PhosphorIconsBold.arrowsLeftRight, size: 15),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        flipAlignmentLabel(),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          child: Container(
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: BoxDecoration(
              border: Border.all(color: context.picposHairline, width: 1.5),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  PhosphorIconsBold.folderOpen,
                  size: 14,
                  color: context.picposMuted,
                ),
                const SizedBox(width: 6),
                Text(
                  tr('ملف'),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: context.picposMuted,
                  ),
                ),
                Icon(
                  PhosphorIconsBold.caretDown,
                  size: 11,
                  color: context.picposMuted,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  PopupMenuItem<_FileAction> _item(
    _FileAction value,
    String key,
    IconData icon,
    String label,
  ) => PopupMenuItem(
    key: Key(key),
    value: value,
    child: Row(
      children: [Icon(icon, size: 15), const SizedBox(width: 8), Text(label)],
    ),
  );
}
