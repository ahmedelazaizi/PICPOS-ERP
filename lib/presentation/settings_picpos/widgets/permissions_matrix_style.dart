import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/theme/app_colors.dart';

// أيقونةُ فئة الصلاحيات ولونُها في مصفوفة الأدوار (دوالُّ خالصة بلا حالة؛ فُصلت
// عن permissions_matrix_picpos.dart كي لا يكبر الملفُّ الكبير).
IconData permissionCategoryIcon(String category) {
  switch (category) {
    case 'pos':
      return PhosphorIconsBold.storefront;
    case 'dashboard':
      return PhosphorIconsBold.chartPieSlice;
    case 'inventory':
      return PhosphorIconsBold.warehouse;
    case 'products':
      return PhosphorIconsBold.package;
    case 'categories':
      return PhosphorIconsBold.folders;
    case 'customers':
      return PhosphorIconsBold.users;
    case 'suppliers':
      return PhosphorIconsBold.truck;
    case 'purchases':
      return PhosphorIconsBold.shoppingCart;
    case 'sales':
      return PhosphorIconsBold.receipt;
    case 'offers':
      return PhosphorIconsBold.tag;
    case 'delivery':
      return PhosphorIconsBold.mapPin;
    case 'tables':
      return PhosphorIconsBold.table;
    case 'kitchen':
      return PhosphorIconsBold.cookingPot;
    case 'treasury':
      return PhosphorIconsBold.vault;
    case 'hr':
      return PhosphorIconsBold.identificationBadge;
    case 'reports':
      return PhosphorIconsBold.chartBar;
    case 'settings':
      return PhosphorIconsBold.gear;
    case 'users':
      return PhosphorIconsBold.userCircle;
    case 'system':
      return PhosphorIconsBold.desktop;
    case 'audit':
      return PhosphorIconsBold.clipboardText;
    case 'loyalty':
      return PhosphorIconsBold.medal;
    case 'distribution':
      return PhosphorIconsBold.truck;
    case 'einvoice':
      return PhosphorIconsBold.fileText;
    case 'accounting':
      return PhosphorIconsBold.bookOpen;
    case 'manufacturing':
      return PhosphorIconsBold.factory;
    case 'assets':
      return PhosphorIconsBold.buildings;
    case 'analytics':
      return PhosphorIconsBold.chartLineUp;
    case 'branches':
      return PhosphorIconsBold.buildingOffice;
    case 'critical_financial':
      return PhosphorIconsBold.shieldWarning;
    case 'bookings':
      return PhosphorIconsBold.calendarCheck;
    default:
      return PhosphorIconsBold.shieldCheck;
  }
}

Color permissionCategoryTint(String category) {
  switch (category) {
    case 'pos':
      return AppColors.primary;
    case 'dashboard':
      return const Color(0xFF6366F1);
    case 'inventory':
      return const Color(0xFF8B5CF6);
    case 'products':
      return AppColors.info;
    case 'categories':
      return const Color(0xFF0891B2);
    case 'customers':
      return AppColors.success;
    case 'suppliers':
      return const Color(0xFFEA580C);
    case 'purchases':
      return const Color(0xFFD97706);
    case 'sales':
      return const Color(0xFF059669);
    case 'offers':
      return AppColors.warning;
    case 'delivery':
      return const Color(0xFFDB2777);
    case 'tables':
      return const Color(0xFF7C3AED);
    case 'kitchen':
      return const Color(0xFFDC2626);
    case 'treasury':
      return const Color(0xFF0D9488);
    case 'hr':
      return const Color(0xFF4F46E5);
    case 'reports':
      return const Color(0xFF2563EB);
    case 'settings':
      return const Color(0xFF64748B);
    case 'users':
      return const Color(0xFFE11D48);
    case 'system':
      return const Color(0xFF475569);
    case 'audit':
      return const Color(0xFF9333EA);
    case 'critical_financial':
      return AppColors.error;
    default:
      return AppColors.primary;
  }
}
