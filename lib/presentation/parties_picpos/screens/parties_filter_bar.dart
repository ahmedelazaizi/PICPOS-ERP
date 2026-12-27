// شريطُ ترشيح «العملاء والموردين» (التصميم B): خانةُ بحثٍ، زرُّ «المجموعات»،
// ثمّ خمسُ رقاقاتٍ للنوع في شاشة «الكل».
//
// ⚠️ **بدلُ `SegmentedButton`** الذي كان يحمل الأشرطةَ الخمسة. والدلالةُ لم
// تتغيّر — انتقاءٌ أُحاديٌّ من خمسةٍ بنفس المعرّفات (`all`/`customer`/
// `supplier`/`delivery`/`both`) — فقط الشكلُ صار حبّاتِ التصميم. وحُفظت
// إمكانيّةُ الوصول: كلُّ حبّةٍ `InkWell` داخلَ `Semantics` منتقاةٍ صراحةً،
// فقارئُ الشاشة يعلن الحالةَ كما كان `SegmentedButton` يفعل.
part of 'parties_picpos_screen.dart';

/// رقاقةُ نوعٍ واحدة — تنقلب إلى لون العلامة حين تُنتقى.
class _PartyTypePill extends StatelessWidget {
  const _PartyTypePill({
    required this.filter,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final PicPosPartyFilter filter;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = context.picposMuted;
    final fg = selected ? Colors.white : theme.textTheme.bodyMedium?.color;

    return Semantics(
      selected: selected,
      button: true,
      label: filter.displayLabel,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(9),
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: selected ? AppColors.primary : Colors.transparent,
              border: Border.all(
                color: selected ? AppColors.primary : theme.dividerColor,
              ),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 13, color: selected ? Colors.white : muted),
                const SizedBox(width: 6),
                Text(
                  filter.displayLabel,
                  style: TextStyle(
                    fontSize: FontScale.compat115,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// أيقونةُ كلِّ ترشيحٍ — مطابقةٌ لما كان `SegmentedButton` يحمله.
IconData _partyFilterIcon(PicPosPartyFilter f) {
  switch (f) {
    case PicPosPartyFilter.all:
      return PhosphorIconsBold.listDashes;
    case PicPosPartyFilter.customer:
      return PhosphorIconsBold.user;
    case PicPosPartyFilter.supplier:
      return PhosphorIconsBold.truck;
    case PicPosPartyFilter.delivery:
      return PhosphorIconsBold.moped;
    case PicPosPartyFilter.both:
      return PhosphorIconsBold.usersThree;
  }
}

/// شريطُ الترشيح الكامل.
class PartiesFilterBar extends StatelessWidget {
  const PartiesFilterBar({
    super.key,
    required this.controller,
    required this.filter,
    required this.onFilterChanged,
    required this.onSearchChanged,
    required this.onGroupsPressed,
    this.showTypeFilters = true,
  });

  final TextEditingController controller;
  final PicPosPartyFilter filter;
  final ValueChanged<PicPosPartyFilter> onFilterChanged;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onGroupsPressed;
  final bool showTypeFilters;

  @override
  Widget build(BuildContext context) {
    final muted = context.picposMuted;

    // ‏`Wrap` لا `Row`: الرقاقاتُ والبحثُ والزرُّ لا تسعُ عرضَ شاشةٍ ضيّقة،
    // و`Row` كانت ستفيض بدل أن تلتفّ. (‏قِيس بفحصِ فيضانٍ صريح.)
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 280,
          child: TextField(
            controller: controller,
            onChanged: onSearchChanged,
            style: const TextStyle(fontSize: FontScale.caption),
            decoration: InputDecoration(
              hintText: tr('البحث بالاسم أو رقم الهاتف...'),
              hintStyle: TextStyle(fontSize: FontScale.caption, color: muted),
              prefixIcon: Icon(
                PhosphorIconsBold.magnifyingGlass,
                size: IconScale.compact,
                color: muted,
              ),
              prefixIconConstraints:
                  const BoxConstraints(minWidth: 34, minHeight: 34),
            ),
          ),
        ),
        OutlinedButton.icon(
          onPressed: onGroupsPressed,
          icon: const Icon(PhosphorIconsBold.usersFour, size: IconScale.compact),
          label: Text(
            tr('المجموعات'),
            style: const TextStyle(fontSize: FontScale.caption),
          ),
        ),
        if (showTypeFilters) ...[
          for (final f in PicPosPartyFilter.values)
            _PartyTypePill(
              filter: f,
              icon: _partyFilterIcon(f),
              selected: filter == f,
              onTap: () => onFilterChanged(f),
            ),
        ],
      ],
    );
  }
}
