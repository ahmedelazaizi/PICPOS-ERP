// شريطُ تبويبات الخزينة بشكل التصميم — كرتٌ بحدٍّ شعريّ، تبويباتٌ بخطٍّ
// سفليٍّ بثلاث نقاط، وحقلُ بحثٍ بعرض ٢٨٠ في آخر الصفّ.
//
// البديلُ كان `TabBar` القياسيّ بمؤشّرٍ يملأ التبويب — شكلٌ آخرُ تماماً.
// وهذا الشريطُ يقود نفسَ `TabController` فلا يتبدّل المنطق.
import 'package:flutter/material.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'treasury_picpos_tokens.dart';

/// تبويبٌ واحد.
typedef TreasuryPicposTab = ({String label, IconData icon});

class TreasuryTabBarPicpos extends StatelessWidget {
  const TreasuryTabBarPicpos({
    super.key,
    required this.controller,
    required this.tabs,
    required this.searchController,
    required this.onSearchChanged,
    required this.searchQuery,
    this.searchHint,
    this.showSearch = true,
  });

  /// في ترتيب B يصير البحثُ في صفّ الأفعال لا في الشريط.
  final bool showSearch;

  final TabController controller;
  final List<TreasuryPicposTab> tabs;
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final String searchQuery;
  final String? searchHint;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: context.picposCard,
        border: Border.all(color: TreasuryPicposTokens.hairlineOf(context)),
        borderRadius: BorderRadius.circular(14),
      ),
      // `AnimatedBuilder` على المتحكّم: التبويبُ النشطُ يتبدّل من الشريط
      // ومن السحب على المحتوى معاً، فيُعاد الرسمُ في الحالتين.
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) => LayoutBuilder(
          builder: (context, c) {
            // دون ٨٨٠ تسقط الأيقونات ويضيق الحشو، وما زاد يتمرّر.
            final roomy = c.maxWidth >= 880;
            return Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < tabs.length; i++)
                          _Tab(
                            label: tabs[i].label,
                            icon: roomy ? tabs[i].icon : null,
                            active: controller.index == i,
                            onTap: () => controller.animateTo(i),
                          ),
                      ],
                    ),
                  ),
                ),
                if (showSearch) ...[
                  SizedBox(
                    width: 280,
                    child: TreasurySearchFieldPicpos(
                      controller: searchController,
                      onChanged: onSearchChanged,
                      query: searchQuery,
                      hint: searchHint,
                    ),
                  ),
                  const SizedBox(width: 2),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// بحثُ الخزينة (سندات، صناديق).
class TreasurySearchFieldPicpos extends StatelessWidget {
  const TreasurySearchFieldPicpos({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.query,
    this.hint,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String query;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        style: const TextStyle(fontSize: FontScale.caption),
        decoration: InputDecoration(
          hintText: hint ?? tr('بحث في الخزينة (سندات، صناديق)...'),
          hintStyle: TextStyle(
            fontSize: FontScale.caption,
            color: context.picposMuted,
          ),
          prefixIcon: const Icon(Icons.search, size: IconScale.small),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 34,
            minHeight: 34,
          ),
          suffixIcon: query.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.clear, size: IconScale.small),
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
          filled: true,
          fillColor: TreasuryPicposTokens.fieldOf(context),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }
}
class _Tab extends StatelessWidget {
  const _Tab({
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
  });

  final String label;
  final IconData? icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = active ? AppColors.primary : context.picposMuted;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(11),
      child: Container(
        height: 40,
        padding: EdgeInsets.symmetric(horizontal: icon == null ? 10 : 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(11),
          border: Border(
            bottom: BorderSide(
              color: active ? AppColors.primary : Colors.transparent,
              width: 3,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: IconScale.small, color: fg),
              const SizedBox(width: 8),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: FontScale.bodySmall,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
