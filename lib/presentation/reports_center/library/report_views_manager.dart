import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_dialog.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'report_library_controller.dart';
import 'report_view_dialog.dart';

/// كل عروض المستخدم وما شورك معه: فتح ونجمة، ولعروضه تعديل وحذف.
Future<void> showReportViewsManager(
  BuildContext context,
  ReportLibraryController library,
) =>
    showDialog<void>(
      context: context,
      builder: (_) => _ReportViewsManager(library),
    );

class _ReportViewsManager extends StatefulWidget {
  const _ReportViewsManager(this.library);

  final ReportLibraryController library;

  @override
  State<_ReportViewsManager> createState() => _ReportViewsManagerState();
}

class _ReportViewsManagerState extends State<_ReportViewsManager> {
  /// عرض ينتظر تأكيد حذفه.
  SavedReportView? _deleting;
  String? _failure;

  ReportLibraryController get _library => widget.library;

  Future<void> _run(Future<String?> action) async {
    final failure = await action;
    if (mounted) setState(() => _failure = failure);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _library,
        builder: (context, _) {
          final views = _library.library.views;
          final deleting = _deleting;
          return PicPosDialog(
            icon: PhosphorIconsBold.bookmarks,
            title: tr('العروض المحفوظة'),
            width: 620,
            scrollable: false,
            cancelLabel: tr('إغلاق'),
            onCancel: () => Navigator.pop(context),
            ask: deleting == null
                ? null
                : PicPosDialogAsk(
                    title: tr('حذف العرض «{name}»؟', {'name': deleting.name}),
                    message:
                        deleting.visibility == ReportViewVisibility.private
                            ? null
                            : tr('سيختفي عند كل من شاركته معه.'),
                    actions: [
                      OutlinedButton(
                        onPressed: () => setState(() => _deleting = null),
                        child: Text(tr('إلغاء')),
                      ),
                      FilledButton(
                        key: const Key('report_view_delete_confirm'),
                        style: PicPosButtonStyles.danger(),
                        onPressed: () {
                          setState(() => _deleting = null);
                          _run(_library.delete(deleting));
                        },
                        child: Text(tr('حذف')),
                      ),
                    ],
                  ),
            body: [
              if (_failure case final failure?) ...[
                PicPosDialogBanner(
                  icon: PhosphorIconsBold.warningCircle,
                  text: failure,
                  color: context.picposInk(PicPosTone.bad),
                ),
                const SizedBox(height: 10),
              ],
              SizedBox(
                height: 380,
                child: views.isEmpty
                    ? PicPosEmptyState(
                        icon: PhosphorIconsBold.bookmarks,
                        title: tr('لا عروض محفوظة'),
                        hint: tr('اعرض تقريراً ثم اضغط «حفظ العرض».'),
                      )
                    : ListView.separated(
                        itemCount: views.length,
                        separatorBuilder: (_, _) =>
                            Divider(height: 1, color: context.picposHairline),
                        itemBuilder: (context, i) => _tile(context, views[i]),
                      ),
              ),
            ],
          );
        },
      );

  Widget _tile(BuildContext context, SavedReportView view) {
    final favorite = _library.library.favorites.contains(view.key);
    return SizedBox(
      key: ValueKey('report_view_${view.name}'),
      height: 54,
      child: Row(children: [
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              Navigator.pop(context);
              _library.open(view.key);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    view.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: FontScale.body,
                      fontWeight: FontWeight.w800,
                      color: context.picposBrandInk,
                    ),
                  ),
                  Text(
                    [
                      _library.reportTitle(view.reportId),
                      _audience(view),
                      if (view.isDefault) tr('يُفتح به التقرير'),
                    ].join(' • '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: FontScale.caption,
                      fontWeight: FontWeight.w600,
                      color: context.picposMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        PicPosIconButton(
          icon: favorite ? PhosphorIconsFill.star : PhosphorIconsRegular.star,
          tooltip: favorite ? tr('إزالة من المفضلة') : tr('إضافة إلى المفضلة'),
          dense: true,
          tone: favorite ? PicPosTone.brand : null,
          onPressed: () => _run(_library.toggleFavorite(view.key)),
        ),
        if (view.isMine) ...[
          const SizedBox(width: 4),
          PicPosIconButton(
            key: ValueKey('report_view_edit_${view.name}'),
            icon: PhosphorIconsBold.pencilSimple,
            tooltip: tr('تعديل العرض'),
            dense: true,
            onPressed: () =>
                showReportViewDialog(context, library: _library, existing: view),
          ),
          const SizedBox(width: 4),
          PicPosIconButton(
            key: ValueKey('report_view_delete_${view.name}'),
            icon: PhosphorIconsBold.trash,
            tooltip: tr('حذف'),
            dense: true,
            tone: PicPosTone.bad,
            onPressed: () => setState(() => _deleting = view),
          ),
        ],
        const SizedBox(width: 10),
      ]),
    );
  }

  String _audience(SavedReportView view) {
    if (!view.isMine) {
      return tr('شاركه {name}', {'name': view.ownerName ?? ''});
    }
    return switch (view.visibility) {
      ReportViewVisibility.private => tr('أنا فقط'),
      ReportViewVisibility.all => tr('كل المستخدمين'),
      ReportViewVisibility.branch => tr('مستخدمو فرع {name}', {
          'name': _library.library.shareBranches[view.branchId] ??
              '${view.branchId}',
        }),
    };
  }
}
