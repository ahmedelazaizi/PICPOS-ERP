import 'package:flutter/material.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/theme/app_colors.dart';
import '../picpos_surface.dart';
import 'picpos_b_atoms.dart';
import 'picpos_b_tokens.dart';

/// كتلةُ القائمة: شريطُ أدواتٍ ٤٨ ← المحتوى ← تذييلُ مجموعٍ ٣٦ (`.listbox`).
///
/// [child] يملأ الارتفاعَ الباقي ويتمرّر وحدَه؛ فالأدواتُ والمجموعُ ظاهران دائماً.
class PicPosListBox extends StatelessWidget {
  const PicPosListBox({
    super.key,
    required this.child,
    this.toolbar = const [],
    this.summary,
    this.footer = const [],
  });

  /// البحثُ والفلاتر. تتمرّر أفقيّاً عند الضيق ولا تفيض.
  final List<Widget> toolbar;

  /// سطرٌ خافتٌ في نهاية شريط الأدوات: «128 صنفاً».
  final String? summary;
  final Widget child;

  /// المجاميع. فارغةٌ ⇒ لا تذييل.
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) => PicPosBox(
    radius: 17,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (toolbar.isNotEmpty || summary != null)
          Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: context.picposHairline)),
            ),
            child: Row(
              children: [
                Expanded(child: _HorizontalRow(children: toolbar)),
                if (summary != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    summary!,
                    style: TextStyle(
                      fontSize: FontScale.micro,
                      fontWeight: FontWeight.w600,
                      color: context.picposMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        Expanded(child: child),
        if (footer.isNotEmpty)
          Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: context.picposField,
              border: Border(top: BorderSide(color: context.picposHairline)),
            ),
            child: DefaultTextStyle.merge(
              style: TextStyle(
                fontSize: FontScale.bodySmall,
                fontWeight: FontWeight.w800,
                color: context.picposText,
              ),
              child: _HorizontalRow(gap: 16, children: footer),
            ),
          ),
      ],
    ),
  );
}

/// صفُّ الفلاتر فوق الجدول بارتفاع ٣٦ (`.filterrow`).
class PicPosFilterRow extends StatelessWidget {
  const PicPosFilterRow({super.key, required this.children, this.end});

  final List<Widget> children;

  /// يلتصق بنهاية السطر («مسح الفلاتر»، عددُ النتائج).
  final Widget? end;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 36,
    child: Row(
      children: [
        Expanded(child: _HorizontalRow(children: children)),
        if (end != null) ...[const SizedBox(width: 8), end!],
      ],
    ),
  );
}

class _HorizontalRow extends StatelessWidget {
  const _HorizontalRow({required this.children, this.gap = 8});

  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final (i, w) in children.indexed) ...[
          if (i > 0) SizedBox(width: gap),
          w,
        ],
      ],
    ),
  );
}

/// فعلٌ بعرض اللوحة كلِّها (`.wide`) داخل [PicPosDetailPanel.actions].
class PicPosWideAction extends StatelessWidget {
  const PicPosWideAction(this.child, {super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// لوحةُ المختار (B1): الاسمُ والحالة ← محتوىً يتمرّر ← أفعالٌ ثابتةٌ أسفلَها.
///
/// بلا مختار: مرّر [empty] (‏`PicPosEmptyState`) فلا يُرسَم سواه.
class PicPosDetailPanel extends StatelessWidget {
  const PicPosDetailPanel({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
    this.tags = const [],
    this.actions = const [],
    this.note,
    this.empty,
  });

  final String title;
  final String? subtitle;

  /// شاراتُ الحالة تحت الاسم.
  final List<Widget> tags;

  /// [PicPosFigureGrid] ثمّ [PicPosLedgerLines] ثمّ البنود.
  final List<Widget> children;

  /// أزرارٌ بنصٍّ كامل، زوجاً زوجاً. «حذف/إلغاء» آخرَها بنمط
  /// [PicPosButtonStyles.dangerOutlined]. والحارسُ (`PermissionGuard`) يبقى حول
  /// الزرّ كما كان.
  final List<Widget> actions;

  /// سببُ تعطيل فعلٍ أو أثرُه — نصٌّ ظاهرٌ لا تلميح.
  final String? note;
  final Widget? empty;

  @override
  Widget build(BuildContext context) {
    if (empty != null) return PicPosBox(radius: 17, child: empty!);
    final line = BorderSide(color: context.picposHairline);
    return PicPosBox(
      radius: 17,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            decoration: BoxDecoration(border: Border(bottom: line)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: FontScale.title,
                    height: 22 / 16,
                    fontWeight: FontWeight.w800,
                    color: context.picposText,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: FontScale.micro,
                      fontWeight: FontWeight.w600,
                      color: context.picposMuted,
                    ),
                  ),
                if (tags.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(spacing: 6, runSpacing: 4, children: tags),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              children: children,
            ),
          ),
          if (actions.isNotEmpty || note != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(border: Border(top: line)),
              child: _ActionGrid(actions: actions, note: note),
            ),
        ],
      ),
    );
  }
}

class _ActionGrid extends StatelessWidget {
  const _ActionGrid({required this.actions, required this.note});

  final List<Widget> actions;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    Widget? pending;
    void flush() {
      if (pending == null) return;
      rows.add(
        Row(
          children: [
            Expanded(child: pending!),
            const SizedBox(width: 8),
            const Spacer(),
          ],
        ),
      );
      pending = null;
    }

    for (final action in actions) {
      if (action is PicPosWideAction) {
        flush();
        rows.add(SizedBox(width: double.infinity, child: action));
      } else if (pending == null) {
        pending = action;
      } else {
        rows.add(
          Row(
            children: [
              Expanded(child: pending!),
              const SizedBox(width: 8),
              Expanded(child: action),
            ],
          ),
        );
        pending = null;
      }
    }
    flush();
    if (note != null) {
      rows.add(
        Text(
          note!,
          style: TextStyle(
            fontSize: FontScale.micro,
            height: 16 / 11,
            fontWeight: FontWeight.w600,
            color: context.picposMuted,
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, row) in rows.indexed) ...[
          if (i > 0) const SizedBox(height: 8),
          row,
        ],
      ],
    );
  }
}

/// عمودُ الفلاتر (B3/B7) أو المجموعات (B6): [children] تتمرّر، و[totals] ثابتةٌ
/// أسفلَه.
class PicPosFilterSidebar extends StatelessWidget {
  const PicPosFilterSidebar({
    super.key,
    required this.children,
    this.totals = const [],
  });

  final List<Widget> children;
  final List<PicPosLedgerLine> totals;

  @override
  Widget build(BuildContext context) => PicPosBox(
    padding: const EdgeInsets.all(10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView.separated(
            itemCount: children.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, i) => children[i],
          ),
        ),
        if (totals.isNotEmpty)
          Container(
            padding: const EdgeInsets.only(top: 4),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: context.picposHairline)),
            ),
            child: PicPosLedgerLines(lines: totals),
          ),
      ],
    ),
  );
}

/// خيارٌ في [PicPosOptionList].
class PicPosListOption<T> {
  const PicPosListOption(this.value, this.label, {this.count});

  final T value;
  final String label;
  final String? count;
}

/// خياراتٌ ظاهرةٌ بارتفاع ٣٤ بدل المنسدلة — حين تقلّ عن ثمانية.
class PicPosOptionList<T> extends StatelessWidget {
  const PicPosOptionList({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelect,
  });

  final List<PicPosListOption<T>> options;
  final T selected;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final o in options)
        Semantics(
          button: true,
          selected: o.value == selected,
          child: Material(
            color: o.value == selected
                ? context.picposSel2
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => onSelect(o.value),
              child: Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    Expanded(child: _label(context, o.label, o.value)),
                    if (o.count != null) _label(context, o.count!, o.value),
                  ],
                ),
              ),
            ),
          ),
        ),
    ],
  );

  Widget _label(BuildContext context, String text, T value) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: FontScale.compat125,
      fontWeight: value == selected ? FontWeight.w800 : FontWeight.w700,
      color: value == selected ? context.picposBrandInk : context.picposText,
    ),
  );
}

/// **B10** صفُّ شجرةٍ ٣٦، وإزاحةُ ٢٠ لكلّ مستوى، وسهمُ الفتح في بداية السطر.
class PicPosTreeRow extends StatelessWidget {
  const PicPosTreeRow({
    super.key,
    required this.label,
    required this.depth,
    required this.onTap,
    this.expanded,
    this.onToggle,
    this.selected = false,
    this.trailing,
  });

  final String label;
  final int depth;
  final VoidCallback onTap;

  /// `null` ⇒ ورقةٌ بلا سهم.
  final bool? expanded;
  final VoidCallback? onToggle;
  final bool selected;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? context.picposSel : Colors.transparent,
    child: InkWell(
      onTap: onTap,
      child: Container(
        height: 36,
        padding: EdgeInsetsDirectional.only(start: 8.0 + depth * 20, end: 12),
        decoration: BoxDecoration(
          border: BorderDirectional(
            start: BorderSide(
              color: selected ? AppColors.primary : Colors.transparent,
              width: 3,
            ),
            bottom: BorderSide(color: context.picposHairline),
          ),
        ),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 24,
              child: expanded == null
                  ? null
                  : InkWell(
                      onTap: onToggle,
                      child: Icon(
                        // `chevron_right` ينعكس وحدَه في RTL.
                        expanded! ? Icons.expand_more : Icons.chevron_right,
                        size: IconScale.action,
                        color: context.picposMuted,
                      ),
                    ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: FontScale.bodySmall,
                  fontWeight: FontWeight.w700,
                  color: context.picposText,
                ),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    ),
  );
}