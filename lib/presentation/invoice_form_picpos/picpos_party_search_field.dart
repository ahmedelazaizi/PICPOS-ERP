// خانةُ العميل/المورد في ترويسة فاتورة PicPos — **بحثٌ نصيٌّ** بالاسم والهاتف
// بدل قائمةٍ منسدلة تفتح حوارَ بحث (طلبُ الشركة، S4.3).
//
// نقيّةٌ بلا مزوّدات (النموذجُ يُختبَر بلا ProviderScope). الاقتراحاتُ تطفو في
// Overlay فوق الخانة ذاتِ الارتفاع الثابت ٧٢ — فلا تُحشَر داخلها (DEFECT-049).
// والحوارُ القديمُ للتصفّح يبقى خلف F4 عبر [onBrowse].
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/theme/app_colors.dart';
import '../../domain/models/picpos_invoice_draft.dart';
import 'picpos_party_credit_line.dart';

/// مطابقاتُ [query] في [parties]: ما **يبدأ** بالنصّ (اسماً أو هاتفاً) أوّلاً ثمّ
/// ما **يحتويه**. مرورٌ واحدٌ بلا فرزٍ كاملٍ، ومقصَّرٌ على [limit] فلا يثقل
/// آلافُ الأطراف.
List<PicPosPartyOption> picposPartyMatches(
  List<PicPosPartyOption> parties,
  String query, {
  int limit = 20,
}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return parties.take(limit).toList();
  final starts = <PicPosPartyOption>[];
  final contains = <PicPosPartyOption>[];
  for (final p in parties) {
    final name = p.name.toLowerCase();
    final phone = p.meta.toLowerCase();
    if (name.startsWith(q) || phone.startsWith(q)) {
      starts.add(p);
      if (starts.length >= limit) break;
    } else if (contains.length < limit &&
        (name.contains(q) || phone.contains(q))) {
      contains.add(p);
    }
  }
  return [...starts, ...contains].take(limit).toList();
}

class PicPosPartySearchField extends StatefulWidget {
  const PicPosPartySearchField({
    super.key,
    required this.parties,
    required this.selected,
    required this.label,
    required this.hint,
    required this.onSelected,
    required this.pendingCredit,
    required this.muted,
    required this.fieldColor,
    required this.textColor,
    this.onBrowse,
  });

  final List<PicPosPartyOption> parties;
  final PicPosPartyOption? selected;
  final String label;
  final String hint;
  final ValueChanged<int> onSelected;

  /// الجزءُ الآجل من الفاتورة الجارية — لمؤشّر الائتمان.
  final double pendingCredit;
  final Color muted;
  final Color fieldColor;
  final Color? textColor;

  /// F4 — التصفّحُ بالحوار القديم.
  final VoidCallback? onBrowse;

  @override
  State<PicPosPartySearchField> createState() => _PicPosPartySearchFieldState();
}

class _PicPosPartySearchFieldState extends State<PicPosPartySearchField> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  String get _selectedName => widget.selected?.name ?? '';

  @override
  void initState() {
    super.initState();
    _controller.text = _selectedName;
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(PicPosPartySearchField old) {
    super.didUpdateWidget(old);
    if (old.selected?.id != widget.selected?.id) _controller.text = _selectedName;
  }

  void _onFocus() {
    if (_focus.hasFocus) {
      // النصُّ الحاليُّ يُستبدَل بالكتابة مباشرةً.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _focus.hasFocus) {
          _controller.selection =
              TextSelection(baseOffset: 0, extentOffset: _controller.text.length);
        }
      });
    } else if (_controller.text != _selectedName) {
      // خروجٌ بلا اختيار: يبقى الطرفُ المختارُ كما كان فلا يكذب النصُّ عليه.
      _controller.text = _selectedName;
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final party = widget.selected;
    final textColor = widget.textColor;
    return Material(
      key: const Key('picpos_party_search_block'),
      color: widget.fieldColor,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            // في عمود المستند الضيّق: بلا دائرة الأحرف (كما في التصميم B).
            if (box.maxWidth >= 300) ...[
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(11),
              ),
              alignment: Alignment.center,
              child: Text(
                party?.initials ?? '؟',
                style: const TextStyle(
                  fontSize: FontScale.bodySmall,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 11),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: FontScale.micro,
                            fontWeight: FontWeight.w800,
                            color: widget.muted,
                          ),
                        ),
                      ),
                      if (party != null && party.meta.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: PicPosPartyPhone(
                              key: const Key('picpos_party_phone'),
                              phone: party.meta,
                              color: widget.muted,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  _field(textColor, party),
                  if (party != null)
                    PicPosPartyMetaLine(
                      creditLimit: party.creditLimit,
                      partyBalance: party.balance,
                      isCashParty: party.isCashParty,
                      pendingCredit: widget.pendingCredit,
                    ),
                ],
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }

  Widget _field(Color? textColor, PicPosPartyOption? party) {
    return RawAutocomplete<PicPosPartyOption>(
      textEditingController: _controller,
      focusNode: _focus,
      displayStringForOption: (o) => o.name,
      optionsBuilder: (v) => picposPartyMatches(
        widget.parties,
        // الاسمُ المختارُ نفسُه ليس استعلاماً: يعرض القائمةَ للتبديل.
        v.text == _selectedName ? '' : v.text,
      ),
      onSelected: (o) => widget.onSelected(o.id),
      fieldViewBuilder: (context, controller, focusNode, onSubmit) => Focus(
        canRequestFocus: false,
        onKeyEvent: (_, e) {
          if (e is KeyDownEvent &&
              e.logicalKey == LogicalKeyboardKey.f4 &&
              widget.onBrowse != null) {
            widget.onBrowse!();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: TextField(
          key: const Key('picpos_party_search_field'),
          controller: controller,
          focusNode: focusNode,
          maxLines: 1,
          onSubmitted: (_) => onSubmit(),
          style: TextStyle(
            fontSize: FontScale.compat135,
            fontWeight: FontWeight.w800,
            color: textColor,
          ),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: EdgeInsets.zero,
            border: InputBorder.none,
            hintText: widget.hint,
            hintStyle: const TextStyle(
              fontSize: FontScale.compat135,
              fontWeight: FontWeight.w800,
              color: AppColors.error,
            ),
          ),
        ),
      ),
      optionsViewBuilder: (context, onSelected, options) {
        final list = options.toList();
        final highlighted = AutocompleteHighlightedOption.of(context);
        return Align(
          alignment: AlignmentDirectional.topStart,
          child: Material(
            elevation: 6,
            borderRadius: BorderRadius.circular(10),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360, maxHeight: 280),
              child: ListView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final o = list[i];
                  return InkWell(
                    key: ValueKey('picpos_party_option_${o.id}'),
                    onTap: () => onSelected(o),
                    child: Container(
                      color: i == highlighted
                          ? AppColors.primary.withValues(alpha: 0.10)
                          : null,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              o.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: FontScale.bodySmall,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (o.meta.isNotEmpty) ...[
                            const SizedBox(width: 12),
                            PicPosPartyPhone(phone: o.meta, color: widget.muted),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
