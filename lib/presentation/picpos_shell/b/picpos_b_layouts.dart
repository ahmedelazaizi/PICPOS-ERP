// هياكلُ أنماط التخطيط B1–B7 وB9 (`د2/01-قواعد-B.md` §4): توزيعُ المناطق وحدَه،
// بلا محتوى ولا منطق. الصفحةُ نفسُها لا تتمرّر؛ كلُّ منطقةٍ تتمرّر وحدَها.
import 'package:flutter/material.dart';

import 'picpos_b_atoms.dart';

/// دون هذا العرض تضيق اللوحةُ الجانبيّةُ ولا تختفي (قبول S-11 عند 1100×700).
const double _compactBody = 1000;

/// منطقةٌ ثابتةُ العرض بجانب منطقةٍ متمدّدة.
class _FixedAndFlex extends StatelessWidget {
  const _FixedAndFlex({
    required this.fixed,
    required this.flex,
    required this.width,
    required this.compactWidth,
    required this.gap,
    required this.fixedFirst,
  });

  final Widget fixed;
  final Widget flex;
  final double width;
  final double compactWidth;
  final double gap;
  final bool fixedFirst;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final wanted = c.maxWidth < _compactBody ? compactWidth : width;
      // نافذةٌ أضيقُ من المدعوم: لا تأكل اللوحةُ أكثرَ من نصف العرض.
      final side = SizedBox(
        width: wanted.clamp(0, (c.maxWidth - gap) / 2).toDouble(),
        child: fixed,
      );
      final rest = Expanded(child: flex);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (fixedFirst) side else rest,
          SizedBox(width: gap),
          if (fixedFirst) rest else side,
        ],
      );
    },
  );
}

/// **B1** (وB10 بشجرةٍ بدل القائمة): قائمةٌ + لوحةُ المختار ٤٠٠.
///
/// [PicPosSplitLayout.masterData] هو **B9**: قائمةٌ ٣٨٠ + نموذجٌ دائم.
class PicPosSplitLayout extends StatelessWidget {
  const PicPosSplitLayout({
    super.key,
    required this.list,
    required this.panel,
    this.panelWidth = 400,
  }) : _listWidth = null;

  const PicPosSplitLayout.masterData({
    super.key,
    required this.list,
    required Widget form,
    double listWidth = 380,
  }) : panel = form,
       panelWidth = 400,
       _listWidth = listWidth;

  final Widget list;
  final Widget panel;
  final double panelWidth;
  final double? _listWidth;

  @override
  Widget build(BuildContext context) {
    final listWidth = _listWidth;
    return listWidth == null
        ? _FixedAndFlex(
            fixed: panel,
            flex: list,
            width: panelWidth,
            compactWidth: panelWidth - 40,
            gap: 12,
            fixedFirst: false,
          )
        : _FixedAndFlex(
            fixed: list,
            flex: panel,
            width: listWidth,
            compactWidth: listWidth - 60,
            gap: 12,
            fixedFirst: true,
          );
  }
}

/// عمودٌ جانبيٌّ في بداية السطر + محتوى: **B3** [PicPosSidebarLayout.filters]،
/// **B6** [PicPosSidebarLayout.groups]، **B7** [PicPosSidebarLayout.report].
class PicPosSidebarLayout extends StatelessWidget {
  const PicPosSidebarLayout.filters({
    super.key,
    required this.sidebar,
    required this.child,
  }) : _width = 236,
       _compact = 208;

  const PicPosSidebarLayout.groups({
    super.key,
    required this.sidebar,
    required this.child,
  }) : _width = 352,
       _compact = 300;

  const PicPosSidebarLayout.report({
    super.key,
    required this.sidebar,
    required this.child,
  }) : _width = 232,
       _compact = 208;

  final Widget sidebar;
  final Widget child;
  final double _width;
  final double _compact;

  @override
  Widget build(BuildContext context) => _FixedAndFlex(
    fixed: sidebar,
    flex: child,
    width: _width,
    compactWidth: _compact,
    gap: 12,
    fixedFirst: true,
  );
}

/// **B4** مستند: عمودُ بياناتٍ ٢٧٦ يتمرّر وحدَه، والبنودُ بارتفاعٍ كامل، وشريطٌ
/// سفليٌّ خارج التمرير دائماً (`PicPosDocumentBar`).
class PicPosDocumentLayout extends StatelessWidget {
  const PicPosDocumentLayout({
    super.key,
    required this.side,
    required this.lines,
    required this.bar,
    this.banner,
  });

  /// الطرفُ ← القابلُ للتحرير ← المشتقُّ بقفل.
  final Widget side;
  final Widget lines;
  final Widget bar;

  /// تنبيهٌ بعرض الصفحة فوق المستند.
  final Widget? banner;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (banner != null) ...[banner!, const SizedBox(height: 8)],
      Expanded(
        child: _FixedAndFlex(
          fixed: SingleChildScrollView(child: side),
          flex: lines,
          width: 276,
          compactWidth: 248,
          gap: 14,
          fixedFirst: true,
        ),
      ),
      const SizedBox(height: 8),
      bar,
    ],
  );
}

/// **B5** نموذجٌ ٤٢٠ + جانبٌ حيٌّ يعرض أثرَ ما يُكتب + شريطُ حفظٍ ٥٦
/// (`PicPosSaveBar`).
class PicPosFormLayout extends StatelessWidget {
  const PicPosFormLayout({
    super.key,
    required this.form,
    required this.live,
    required this.saveBar,
  });

  final Widget form;
  final Widget live;
  final Widget saveBar;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: _FixedAndFlex(
          fixed: PicPosBox(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: form,
            ),
          ),
          flex: live,
          width: 420,
          compactWidth: 380,
          gap: 14,
          fixedFirst: true,
        ),
      ),
      const SizedBox(height: 8),
      saveBar,
    ],
  );
}