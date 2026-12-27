import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../core/design_system/type_scale.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_surface.dart';

/// بطاقةُ الصنف ملفاً متّصلاً (التصميم B · `06-item-card-B.html`): فهرسٌ جانبيّ
/// ← الأقسامُ كلُّها في صفحةٍ تتمرّر ← عمودُ الملخّص. الفهرسُ ينقل إلى القسم
/// ولا يُخفي غيرَه.
class ItemCardSections extends StatefulWidget {
  const ItemCardSections({
    super.key,
    required this.sections,
    required this.summary,
  });

  /// (العنوان، المحتوى) بترتيب ظهورها.
  final List<(String, Widget)> sections;
  final Widget summary;

  @override
  State<ItemCardSections> createState() => _ItemCardSectionsState();
}

class _ItemCardSectionsState extends State<ItemCardSections> {
  final _scroll = ScrollController();
  final _keys = <String, GlobalKey>{};
  String? _active;

  /// أثناء الانتقال من الفهرس لا يغيّر التمريرُ القسمَ المختار.
  bool _jumping = false;

  /// دون هذا العرض يضيق الفهرسُ والملخّصُ ولا يختفيان (١١٠٠×٧٠٠).
  static const double _compactBelow = 1000;

  GlobalKey _keyOf(String title) => _keys.putIfAbsent(title, GlobalKey.new);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_jumping) return;
    String? current;
    for (final (title, _) in widget.sections) {
      final box = _keys[title]?.currentContext?.findRenderObject();
      if (box == null) continue;
      final top = RenderAbstractViewport.of(box).getOffsetToReveal(box, 0).offset;
      if (top <= _scroll.offset + 40) current = title;
    }
    if (current != null && current != _active) {
      setState(() => _active = current);
    }
  }

  Future<void> _jumpTo(String title) async {
    final target = _keys[title]?.currentContext;
    if (target == null) return;
    setState(() => _active = title);
    _jumping = true;
    await Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 200),
    );
    _jumping = false;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final compact = c.maxWidth < _compactBelow;
      final titles = [for (final (title, _) in widget.sections) title];
      final active = titles.contains(_active) ? _active : titles.first;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: compact ? 150 : 190,
            child: PicPosBox(
              padding: const EdgeInsets.all(6),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final title in titles)
                      _tocEntry(context, title, selected: title == active),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SingleChildScrollView(
              controller: _scroll,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (title, child) in widget.sections)
                    _section(context, title, child),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: compact ? 240 : 300,
            child: PicPosBox(
              // زرُّ المساعد العائم يقع على أسفل هذا العمود؛ فتنتهي نافذةُ
              // التمرير فوقه بدل أن يغطّي آخرَ أسطرها.
              child: Padding(
                padding: const EdgeInsets.only(bottom: 48),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(14),
                  child: widget.summary,
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _tocEntry(
    BuildContext context,
    String title, {
    required bool selected,
  }) => Semantics(
    selected: selected,
    button: true,
    child: Material(
      color: selected ? context.picposSel : Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        key: ValueKey('item-toc-$title'),
        borderRadius: BorderRadius.circular(9),
        onTap: () => _jumpTo(title),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Text(
            title,
            style: TextStyle(
              fontSize: FontScale.caption,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: selected ? context.picposBrandInk : context.picposText,
            ),
          ),
        ),
      ),
    ),
  );

  Widget _section(BuildContext context, String title, Widget child) => Padding(
    key: _keyOf(title),
    padding: const EdgeInsets.only(bottom: 12),
    child: PicPosBox(
      key: ValueKey('item-section-$title'),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: FontScale.title,
              fontWeight: FontWeight.w800,
              color: context.picposText,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    ),
  );
}
