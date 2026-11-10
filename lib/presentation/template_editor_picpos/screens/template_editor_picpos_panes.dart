part of 'template_editor_picpos_screen.dart';

// أجزاءُ شاشة المحرّر: الشريطُ العلويّ · لوحةُ اللوحة (الكانفس) · لوحةُ المعاينة.
// نُقلت كما هي من الشاشة لسقف الحجم — بلا تغييرٍ في السلوك.

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.state,
    required this.editor,
    required this.onSave,
  });

  final EditorState state;
  final TemplateEditorNotifier editor;
  final Future<void> Function() onSave;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: BoxDecoration(
        color: context.picposCard,
        border: Border(bottom: BorderSide(color: context.picposHairline)),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          EditorFileGroup(dirty: state.isDirty, onSave: onSave),
          const SizedBox(width: 6),
          for (final p in _papers)
            _Chip(
              label: p.label,
              on: paperChipOn(
                documentWidthMm: state.document.paper.widthMm,
                chipWidthMm: p.w,
              ),
              onTap: () => editor.paper(widthMm: p.w, heightMm: p.h),
            ),
          const SizedBox(width: 6),
          _Chip(
            icon: PhosphorIconsBold.arrowUUpLeft,
            label: tr('تراجع'),
            on: false,
            onTap: editor.undo,
          ),
          _Chip(
            icon: PhosphorIconsBold.arrowUUpRight,
            label: tr('إعادة'),
            on: false,
            onTap: editor.redo,
          ),
          const SizedBox(width: 6),
          _Chip(
            icon: PhosphorIconsBold.minus,
            on: false,
            onTap: () => editor.setZoom(state.zoom - 0.25),
          ),
          Text(
            tr('{p0}٪', {'p0': (state.zoom * 100).round()}),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: context.picposText,
            ),
          ),
          _Chip(
            icon: PhosphorIconsBold.plus,
            on: false,
            onTap: () => editor.setZoom(state.zoom + 0.25),
          ),
          const SizedBox(width: 6),
          _Chip(
            icon: PhosphorIconsBold.gridNine,
            label: tr('محاذاة للشبكة'),
            on: state.snapToGrid,
            onTap: editor.toggleSnap,
          ),
          if (state.document.isThemable) const EditorThemeButton(),
          _Chip(
            icon: state.previewMode
                ? PhosphorIconsBold.pencilSimple
                : PhosphorIconsBold.eye,
            label: state.previewMode
                ? tr('عودة للتحرير')
                : tr('معاينة بالبيانات'),
            on: state.previewMode,
            onTap: editor.togglePreview,
          ),
        ],
      ),
    );
  }
}

typedef _Chip = EditorChip;
typedef _Badge = EditorBadge;

class _CanvasPane extends ConsumerStatefulWidget {
  const _CanvasPane({required this.state, required this.editor});

  final EditorState state;
  final TemplateEditorNotifier editor;

  @override
  ConsumerState<_CanvasPane> createState() => _CanvasPaneState();
}

class _CanvasPaneState extends ConsumerState<_CanvasPane> {
  static const _hintPreferenceKey = 'template_editor_pointer_hint_dismissed';
  bool _hintDismissed = false;

  @override
  void initState() {
    super.initState();
    _restoreHintPreference();
  }

  Future<void> _restoreHintPreference() async {
    final preferences = await SharedPreferences.getInstance();
    if (mounted) {
      setState(
        () => _hintDismissed = preferences.getBool(_hintPreferenceKey) ?? false,
      );
    }
  }

  Future<void> _dismissHint() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_hintPreferenceKey, true);
    if (mounted) setState(() => _hintDismissed = true);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final editor = widget.editor;
    return Column(
      children: [
        if (!_hintDismissed)
          Material(
            color: const Color(0xFFEAF2FF),
            child: Row(
              children: [
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    tr(
                      'اسحب العنصر أو رأس العمود للتعديل. Alt للحركة الحرة وShift للحفاظ على تناسب الحجم.',
                    ),
                    key: const ValueKey('template-editor-pointer-hint'),
                  ),
                ),
                IconButton(
                  key: const ValueKey('dismiss-template-editor-pointer-hint'),
                  tooltip: tr('إخفاء التلميح'),
                  onPressed: _dismissHint,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
        Expanded(
          child: DragTarget<String>(
            onAcceptWithDetails: (details) =>
                editor.addField(details.data, labelAr: details.data),
            builder: (context, candidates, rejected) => Listener(
              onPointerSignal: (event) {
                if (event is PointerScrollEvent &&
                    HardwareKeyboard.instance.isControlPressed) {
                  editor.setZoom(
                    state.zoom + (event.scrollDelta.dy < 0 ? 0.1 : -0.1),
                  );
                }
              },
              child: Container(
                color: context.picposIsDark
                    ? const Color(0xFF060C16)
                    : const Color(0xFFE2E8F2),
                child: EditorCanvas(
                  document: state.document,
                  values: ref.watch(editorSampleValuesProvider),
                  rows: ref.watch(editorSampleRowsProvider),
                  zoom: state.zoom,
                  showGrid: state.snapToGrid,
                  selectedBand: state.selection.bandId,
                  selectedElement: state.selection.elementId,
                  onSelectBand: (band) =>
                      editor.select(EditorSelection.band(band)),
                  onSelectElement: (band, id) =>
                      editor.select(EditorSelection.element(band, id)),
                  onSelectTable: () =>
                      editor.select(const EditorSelection.table()),
                  onMove: editor.move,
                  onResize: (band, id, x, y, width, height, {snap = true}) =>
                      editor.resize(band, id, x, y, width, height, snap: snap),
                  onResizeColumn: editor.columnResizeBoundary,
                  onEditTable: editor.table,
                  onColumnToggle: editor.columnToggle,
                  onColumnMove: editor.columnMove,
                  onColumnEdit: editor.columnEdit,
                  onAddColumn: editor.columnAdd,
                  onRemoveColumn: editor.columnRemove,
                  onInteractiveEditStart: editor.beginInteractiveEdit,
                  onInteractiveEditEnd: editor.commitInteractiveEdit,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// وضعُ المعاينة — **بالمحرّك نفسِه**، لا راسمَ ثانٍ.
class _PreviewPane extends ConsumerWidget {
  const _PreviewPane();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pages = ref.watch(editorPreviewPagesProvider);

    if (pages.isEmpty) {
      return PicPosEmptyState(
        icon: PhosphorIconsBold.warningOctagon,
        title: tr('لم تنتج الورقةُ صفحةً'),
        hint: tr('القالبُ بلا عناصرَ ظاهرة، أو الحسابُ انهار'),
      );
    }

    return Container(
      color: context.picposIsDark
          ? const Color(0xFF060C16)
          : const Color(0xFFE2E8F2),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final p in pages) ...[
                SheetPreviewView(
                  widthMm: p.widthMm,
                  heightMm: p.heightMm,
                  ops: p.ops,
                  caption: tr('صفحة {p0} من {p1}', {
                    'p0': p.number,
                    'p1': p.count,
                  }),
                ),
                const SizedBox(width: 20),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
