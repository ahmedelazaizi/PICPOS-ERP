// B8 (ورقة إعدادات) · B11 (لوحة عمل) · B12 (محرّر) · B13 (صفحة مانعة).
import 'package:flutter/material.dart';

import '../../../core/design_system/type_scale.dart';
import '../picpos_surface.dart';
import 'picpos_b_atoms.dart';
import 'picpos_b_tokens.dart';

/// **B8** كتلةُ إعداد: عنوانُها وأثرُها في عمود ٢٧٢، ومحتواها بجانبه. الكتلُ
/// تفصلها خطوطٌ لا بطاقات.
class PicPosSettingsBlock extends StatelessWidget {
  const PicPosSettingsBlock({
    super.key,
    required this.title,
    required this.child,
    this.effect,
  });

  final String title;

  /// ما يفعله الإعداد — بجانب المفتاح لا في تلميح.
  final String? effect;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: FontScale.compat145,
            fontWeight: FontWeight.w800,
            color: context.picposText,
          ),
        ),
        if (effect != null)
          Text(
            effect!,
            style: TextStyle(
              fontSize: FontScale.caption,
              height: 1.5,
              fontWeight: FontWeight.w600,
              color: context.picposMuted,
            ),
          ),
      ],
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.picposHairline)),
      ),
      child: LayoutBuilder(
        builder: (context, c) => c.maxWidth < 640
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [heading, const SizedBox(height: 10), child],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 272, child: heading),
                  const SizedBox(width: 20),
                  Expanded(child: child),
                ],
              ),
      ),
    );
  }
}

/// عمودٌ في [PicPosBoard]: اسمُه وعددُه، وبطاقاتُه تتمرّر وحدَها.
class PicPosBoardColumn {
  const PicPosBoardColumn({
    required this.title,
    required this.itemCount,
    required this.itemBuilder,
    this.tone = PicPosTone.neutral,
    this.empty,
  });

  final String title;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final PicPosTone tone;

  /// ما يُرسم بدل البطاقات حين يكون العمودُ فارغاً.
  final Widget? empty;
}

/// **B11** لوحةُ عمل: أعمدةٌ متساوية، الأعجلُ أوّلاً. تضيق فتتمرّر أفقيّاً دون
/// [minColumnWidth] لكلّ عمود.
class PicPosBoard extends StatelessWidget {
  const PicPosBoard({
    super.key,
    required this.columns,
    this.minColumnWidth = 220,
  });

  final List<PicPosBoardColumn> columns;
  final double minColumnWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      const gap = 12.0;
      final free = c.maxWidth - gap * (columns.length - 1);
      final fair = free / columns.length;
      final width = fair < minColumnWidth ? minColumnWidth : fair;
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          height: c.maxHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, column) in columns.indexed) ...[
                if (i > 0) const SizedBox(width: gap),
                SizedBox(width: width, child: _column(context, column)),
              ],
            ],
          ),
        ),
      );
    },
  );

  Widget _column(BuildContext context, PicPosBoardColumn column) => PicPosBox(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          color: context.picposField,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  column.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: FontScale.bodySmall,
                    fontWeight: FontWeight.w800,
                    color: context.picposText,
                  ),
                ),
              ),
              PicPosPill('${column.itemCount}', tone: column.tone),
            ],
          ),
        ),
        Expanded(
          child: column.itemCount == 0 && column.empty != null
              ? column.empty!
              : ListView.separated(
                  padding: const EdgeInsets.all(8),
                  itemCount: column.itemCount,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: column.itemBuilder,
                ),
        ),
      ],
    ),
  );
}

/// **B12** محرّر: أدواتٌ ٢٤٠ · قماش · خصائصُ ٣٠٠، وشريطُ أدواتٍ ٤٠ فوقها.
class PicPosEditorLayout extends StatelessWidget {
  const PicPosEditorLayout({
    super.key,
    required this.tools,
    required this.canvas,
    required this.properties,
    this.toolStrip = const [],
  });

  final Widget tools;
  final Widget canvas;
  final Widget properties;
  final List<Widget> toolStrip;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final tight = c.maxWidth < 1000;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (toolStrip.isNotEmpty) ...[
            SizedBox(
              height: 40,
              child: PicPosBox(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: toolStrip.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => Center(child: toolStrip[i]),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: tight ? 200 : 240, child: PicPosBox(child: tools)),
                const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: Theme.of(context).scaffoldBackgroundColor,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: context.picposHairline),
                    ),
                    child: canvas,
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: tight ? 260 : 300,
                  child: PicPosBox(child: properties),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

/// **B13** صفحةٌ مانعة (دخول، قفل، خطأ): بطاقةُ ٤٨٠ في الوسط بلا قائمةٍ جانبيّة.
///
/// [details] تشخيصٌ مطويّ؛ السببُ بلغة المستخدم في [message].
class PicPosBlockingPage extends StatelessWidget {
  const PicPosBlockingPage({
    super.key,
    required this.title,
    required this.children,
    this.icon,
    this.message,
    this.tone = PicPosTone.brand,
    this.detailsLabel,
    this.details,
    this.width = 480,
  });

  final IconData? icon;
  final String title;
  final String? message;
  final PicPosTone tone;
  final List<Widget> children;
  final String? detailsLabel;
  final Widget? details;
  final double width;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width),
          child: PicPosBox(
            radius: 18,
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (icon != null)
                  Center(
                    child: Container(
                      width: 56,
                      height: 56,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: context.picposToneFill(tone),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        icon,
                        size: IconScale.large,
                        color: context.picposInk(tone),
                      ),
                    ),
                  ),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: FontScale.section,
                    fontWeight: FontWeight.w800,
                    color: context.picposText,
                  ),
                ),
                if (message != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      message!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: FontScale.bodySmall,
                        height: 1.7,
                        fontWeight: FontWeight.w600,
                        color: context.picposMuted,
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                ...children,
                if (details != null)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(
                      detailsLabel ?? '',
                      style: TextStyle(
                        fontSize: FontScale.caption,
                        fontWeight: FontWeight.w700,
                        color: context.picposMuted,
                      ),
                    ),
                    children: [details!],
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}