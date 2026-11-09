// «معرض القوالب الجاهزة» — تصاميمُ الفواتير المولَّدة تُثبَّت عند الطلب.
//
// «استخدم» تنسخ التصميمَ إلى المكتبة **غيرَ مُفعَّل**؛ «استخدم وفعّل» تُثبّته
// ثم تُفعّله للمستند بآليّة التفعيل نفسِها في لوحة التفاصيل (كلُّ الفروع
// والطابعات · العربية). لا شيءَ يُكتب في القاعدة قبل الضغط.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/providers/ready_gallery_providers.dart';
import '../../../data/providers/template_library_providers.dart';
import '../../../domain/models/ready_gallery.dart';
import '../../../domain/printing/template_theme_palette.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../../picpos_shell/template_theme_picker.dart';
import 'ready_gallery_card.dart';

/// يفتح المعرض. يُرجع معرِّفَ آخر قالبٍ ثُبّت أو `null`.
Future<int?> showReadyGallerySheet(BuildContext context) => showDialog<int>(
  context: context,
  builder: (_) => const Dialog(child: ReadyGallerySheet()),
);

/// Paper chips run from the largest sheet to the narrowest roll; a paper the
/// app does not know yet comes last, labelled by its catalog name.
const _paperOrder = ['A4', 'A5', '80mm', '58mm'];

int _paperRank(String paper) {
  final i = _paperOrder.indexOf(paper);
  return i < 0 ? _paperOrder.length : i;
}

String _paperLabel(String paper) => switch (paper) {
  'A5' => tr('A5 · نصف صفحة'),
  '80mm' => tr('حراري 80mm'),
  '58mm' => tr('حراري 58mm'),
  _ => paper,
};

class ReadyGallerySheet extends ConsumerStatefulWidget {
  const ReadyGallerySheet({super.key});

  @override
  ConsumerState<ReadyGallerySheet> createState() => _ReadyGallerySheetState();
}

class _ReadyGallerySheetState extends ConsumerState<ReadyGallerySheet> {
  String? _paper;
  String? _documentType;
  String? _busyId;
  String? _message;
  bool _failed = false;

  /// لونُ المعرض: يُرسم به المصغَّرات ويُثبَّت به التصميم.
  ReadyThemeChoice _choice = const ReadyThemeChoice();

  /// آخرُ قائمةٍ قُرئت — تبقى ظاهرةً أثناء إعادة رسم المصغَّرات بلونٍ جديد.
  List<ReadyDesign>? _last;

  @override
  Widget build(BuildContext context) {
    final designs = ref.watch(readyDesignsProvider(_choice));
    _last = designs.asData?.value ?? _last;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SizedBox(
        width: 820,
        height: 640,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(context),
            Expanded(
              child: designs.hasError
                  ? PicPosEmptyState(
                      icon: PhosphorIconsBold.warning,
                      title: tr('تعذّرت قراءةُ معرض القوالب'),
                      hint: '${designs.error}',
                    )
                  : _last == null
                  ? const Center(child: CircularProgressIndicator())
                  : _body(_last!),
            ),
          ],
        ),
      ),
    );
  }

  /// صفُّ اللون في رأس المعرض: «استخدم» تثبّت التصميمَ بهذا اللون.
  Widget _themePicker() => TemplateThemePicker(
    showDefault: true,
    showHex: false,
    accent: _choice.accent,
    grayscale: _choice.grayscale,
    thermal: _paper != null && isThermalPaperLabel(_paper!),
    onAccent: (a) => setState(
      () => _choice = ReadyThemeChoice(accent: a, grayscale: _choice.grayscale),
    ),
    onGrayscale: (g) => setState(
      () => _choice = ReadyThemeChoice(accent: _choice.accent, grayscale: g),
    ),
  );

  Widget _header(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 6),
    child: Row(
      children: [
        Icon(
          PhosphorIconsBold.squaresFour,
          size: 18,
          color: context.picposBrandInk,
        ),
        const SizedBox(width: 8),
        Text(
          tr('معرض القوالب الجاهزة'),
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: context.picposText,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: _themePicker()),
        IconButton(
          icon: const Icon(PhosphorIconsBold.x, size: 16),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    ),
  );

  Widget _body(List<ReadyDesign> all) {
    final visible = [
      for (final d in all)
        if ((_paper == null || d.paper == _paper) &&
            (_documentType == null || d.documentType == _documentType))
          d,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            tr(
              '«استخدم» تنسخ التصميمَ إلى المكتبة دون تفعيل، و«استخدم وفعّل» تجعله قالبَ الطباعة لهذا المستند.',
            ),
            style: TextStyle(fontSize: 11.5, color: context.picposMuted),
          ),
        ),
        _filters(all),
        if (_message != null)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 6),
            child: Text(
              _message!,
              key: const Key('ready-message'),
              style: TextStyle(
                fontSize: 12,
                color: _failed ? AppColors.error : AppColors.success,
              ),
            ),
          ),
        Expanded(
          child: visible.isEmpty
              ? Center(
                  child: Text(
                    tr('لا تصاميمَ تطابق المرشّح'),
                    style: TextStyle(color: context.picposMuted),
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.all(16),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 240,
                    mainAxisExtent: 360,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: visible.length,
                  itemBuilder: (_, i) => _card(visible[i]),
                ),
        ),
      ],
    );
  }

  Widget _filters(List<ReadyDesign> all) {
    final papers = {for (final d in all) d.paper}.toList()
      ..sort((a, b) => _paperRank(a).compareTo(_paperRank(b)));
    final documents = {for (final d in all) d.documentType}.toList()..sort();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(tr('الورق'), style: TextStyle(color: context.picposMuted)),
          for (final p in <String?>[null, ...papers])
            ChoiceChip(
              key: Key('ready-filter-paper-${p ?? 'all'}'),
              label: Text(p == null ? tr('الكل') : _paperLabel(p)),
              selected: _paper == p,
              onSelected: (_) => setState(() => _paper = p),
            ),
          const SizedBox(width: 12),
          Text(tr('المستند'), style: TextStyle(color: context.picposMuted)),
          for (final t in <String?>[null, ...documents])
            ChoiceChip(
              key: Key('ready-filter-doc-${t ?? 'all'}'),
              label: Text(t == null ? tr('الكل') : tr(documentTypeLabel(t))),
              selected: _documentType == t,
              onSelected: (_) => setState(() => _documentType = t),
            ),
        ],
      ),
    );
  }

  Widget _card(ReadyDesign d) => ReadyGalleryCard(
    key: Key('ready-card-${d.id}'),
    design: d,
    busy: _busyId == d.id,
    onUse: () => _run(d, activate: false),
    onUseAndActivate: () => _run(d, activate: true),
    onActivate: () => _run(d, activate: true),
  );

  Future<void> _run(ReadyDesign d, {required bool activate}) async {
    setState(() {
      _busyId = d.id;
      _message = null;
    });
    try {
      final service = ref.read(readyGalleryServiceProvider);
      final id = await service.install(d.id, choice: _choice);
      // التثبيتُ وقع فعلاً ولو أخفق التفعيلُ بعده: المكتبةُ تُحدَّث أوّلاً.
      ref.read(templateLibraryRefreshProvider.notifier).bump();
      ref.read(selectedTemplateIdProvider.notifier).set(id);
      var cancelled = 0;
      if (activate) {
        cancelled = await service.activate(
          templateId: id,
          documentType: d.documentType,
        );
        ref.read(templateLibraryRefreshProvider.notifier).bump();
      }
      if (!mounted) return;
      setState(() {
        _busyId = null;
        _failed = false;
        _message = activate
            ? tr('ثُبّت «{name}» وفُعّل للمستند {doc}{extra}', {
                'name': d.name,
                'doc': tr(documentTypeLabel(d.documentType)),
                'extra': cancelled == 0
                    ? ''
                    : tr(' · أُلغيت {n} رابطة متعارضة', {'n': cancelled}),
              })
            : tr('ثُبّت «{name}» في المكتبة', {'name': d.name});
      });
    } catch (e) {
      // الإخفاقُ يُقال ولا يُبتلع.
      if (!mounted) return;
      setState(() {
        _busyId = null;
        _failed = true;
        _message = tr('تعذّر تثبيتُ «{name}»: {e}', {'name': d.name, 'e': e});
      });
    }
  }
}
