import 'package:picpos_erp/core/design_system/type_scale.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import 'dart:ui' as ui;
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../core/theme/app_colors.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_surface.dart';

/// B7 — Built-in Help Center widget.
/// Displays common questions and guides for the ERP system.
class HelpCenterScreen extends StatefulWidget {
  const HelpCenterScreen({super.key});

  @override
  State<HelpCenterScreen> createState() => _HelpCenterScreenState();
}

class _HelpCenterScreenState extends State<HelpCenterScreen> {
  String _searchQuery = '';
  int? _expandedIndex;

  static List<_HelpSection> get _sections => [
    _HelpSection(
      title: tr('البدء السريع'),
      icon: PhosphorIconsBold.rocketLaunch,
      items: [
        _HelpItem(
          question: tr('كيف أضيف صنف جديد؟'),
          answer: tr('اذهب إلى "الأصناف" ← اضغط زر "إضافة" ← املأ البيانات (الاسم، الكود، السعر، التكلفة) ← اضغط "حفظ".\n\nيمكنك أيضاً إضافة باركود وصورة للصنف.'),
        ),
        _HelpItem(
          question: tr('كيف أنشئ فاتورة بيع؟'),
          answer: tr('اذهب إلى "البيع السريع" ← اختر الأصناف من القائمة أو امسح الباركود ← حدد الكمية ← اضغط "إتمام البيع" ← اختر طريقة الدفع.'),
        ),
        _HelpItem(
          question: tr('كيف أضيف عميل أو مورد؟'),
          answer: tr('اذهب إلى "العملاء والموردين" ← اضغط "إضافة" ← اختر النوع (عميل/مورد) ← أدخل الاسم والهاتف ← اضغط "حفظ".'),
        ),
      ],
    ),
    _HelpSection(
      title: tr('إدارة المخزون'),
      icon: PhosphorIconsBold.warehouse,
      items: [
        _HelpItem(
          question: tr('كيف أتابع المخزون؟'),
          answer: tr('اذهب إلى "المخزون" لرؤية إجمالي المخزون لكل صنف.\n\nالنظام يحدّث المخزون تلقائياً عند كل عملية بيع أو شراء.\n\nاضبط "الحد الأدنى" لكل صنف لتلقي تنبيهات عند قرب نفاده.'),
        ),
        _HelpItem(
          question: tr('كيف أعمل جرد؟'),
          answer: tr('اذهب إلى "المخزون" ← "جرد المخزون" ← اختر المخزن ← أدخل الكميات الفعلية ← النظام يحسب الفروقات تلقائياً ← اعتمد الجرد.'),
        ),
      ],
    ),
    _HelpSection(
      title: tr('التقارير والمالية'),
      icon: PhosphorIconsBold.chartBar,
      items: [
        _HelpItem(
          question: tr('أين أجد تقرير الأرباح والخسائر؟'),
          answer: tr('اذهب إلى "التقارير" ← "القوائم المالية" ← تبويب "قائمة الدخل".\n\nيمكنك تحديد الفترة الزمنية ومركز التكلفة وتصدير التقرير إلى Excel أو PDF.'),
        ),
        _HelpItem(
          question: tr('كيف أصدّر تقرير Excel؟'),
          answer: tr('في أي شاشة تقارير، اضغط على أيقونة Excel في شريط الأدوات.\n\nسيتم حفظ الملف تلقائياً ويمكنك فتحه مباشرة.'),
        ),
        _HelpItem(
          question: tr('كيف أشوف مبيعات اليوم؟'),
          answer: tr('لوحة التحكم تعرض ملخص مبيعات اليوم تلقائياً.\n\nللتفاصيل: اذهب إلى "التقارير" ← "تقرير المبيعات" واختر الفترة "اليوم".'),
        ),
      ],
    ),
    _HelpSection(
      title: tr('الإعدادات والنظام'),
      icon: PhosphorIconsBold.gear,
      items: [
        _HelpItem(
          question: tr('كيف أوصّل الطابعة؟'),
          answer: tr('اذهب إلى "الإعدادات" ← "إعدادات الأجهزة" ← "الطابعة" ← اختر نوع الاتصال (USB أو شبكة) ← اختر الطابعة ← اضغط "حفظ".'),
        ),
        _HelpItem(
          question: tr('كيف أعمل نسخة احتياطية؟'),
          answer: tr('اذهب إلى "الإعدادات" ← "النسخ الاحتياطي" ← اضغط "إنشاء نسخة" ← اختر مكان الحفظ.\n\n⚠️ ننصح بعمل نسخة احتياطية يومياً وحفظها على USB أو سحابة.'),
        ),
        _HelpItem(
          question: tr('كيف أضيف موظف جديد؟'),
          answer: tr('اذهب إلى "الإعدادات" ← "إدارة المستخدمين" ← "إضافة مستخدم" ← أدخل البيانات واختر الصلاحيات ← اضغط "حفظ".'),
        ),
      ],
    ),
  ];

  List<_HelpSection> get _filteredSections {
    if (_searchQuery.isEmpty) return _sections;
    return _sections
        .map((section) {
          final filtered = section.items
              .where((item) =>
                  item.question.contains(_searchQuery) ||
                  item.answer.contains(_searchQuery))
              .toList();
          if (filtered.isEmpty) return null;
          return _HelpSection(
            title: section.title,
            icon: section.icon,
            items: filtered,
          );
        })
        .whereType<_HelpSection>()
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final sections = _filteredSections;

    return Directionality(
      textDirection: ui.TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          title:  Text(tr('مركز المساعدة')),
        ),
        body: Column(
          children: [
            // Search bar
            Container(
              margin: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.grey.withValues(alpha: 0.1),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: TextField(
                onChanged: (v) => setState(() => _searchQuery = v),
                decoration:  InputDecoration(
                  hintText: tr('ابحث عن سؤال...'),
                  prefixIcon: const Icon(PhosphorIconsBold.magnifyingGlass, size: IconScale.action),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                ),
              ),
            ),
            // Help sections
            Expanded(
              child: sections.isEmpty
                  ?  Center(child: Text(tr('لا توجد نتائج')))
                  : ListView.builder(
                      padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 16),
                      itemCount: sections.length,
                      itemBuilder: (context, sectionIndex) {
                        final section = sections[sectionIndex];
                        return _buildSection(section, sectionIndex);
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSection(_HelpSection section, int sectionIndex) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(section.icon, color: AppColors.primary, size: IconScale.medium),
                const SizedBox(width: 10),
                Text(
                  section.title,
                  style: const TextStyle(
                    fontSize: FontScale.title,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          ...section.items.asMap().entries.map((entry) {
            final globalIndex = sectionIndex * 100 + entry.key;
            final item = entry.value;
            final isExpanded = _expandedIndex == globalIndex;

            return Column(
              children: [
                InkWell(
                  onTap: () => setState(() {
                    _expandedIndex = isExpanded ? null : globalIndex;
                  }),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    child: Row(
                      children: [
                        Icon(
                          isExpanded
                              ? PhosphorIconsBold.caretDown
                              : PhosphorIconsBold.caretLeft,
                          size: IconScale.compact,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            item.question,
                            style: TextStyle(
                              fontSize: FontScale.bodySmall,
                              fontWeight: isExpanded
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (isExpanded)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsetsDirectional.fromSTEB(16, 0, 40, 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      item.answer,
                      style: TextStyle(
                          fontSize: FontScale.compat125,
                          height: 1.6,
                          color: context.picposSecondary),
                    ),
                  ),
                if (entry.key < section.items.length - 1)
                  const Divider(height: 1, indent: 40),
              ],
            );
          }),
        ],
      ),
    );
  }
}

class _HelpSection {
  final String title;
  final IconData icon;
  final List<_HelpItem> items;

  const _HelpSection({
    required this.title,
    required this.icon,
    required this.items,
  });
}

class _HelpItem {
  final String question;
  final String answer;

  const _HelpItem({required this.question, required this.answer});
}
