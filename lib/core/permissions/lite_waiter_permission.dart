// صلاحيةُ ظهورِ المستخدم في قائمةِ النُّدُل بـ«لايت» (LITE-2b ف-11).
//
// فلترُ قائمةٍ لا إنفاذٌ لعملية: تُعرَّف هنا في core لا في طبقة البيانات حتى لا
// يعدّها تدقيقُ الصلاحيات (tool/permission_audit.dart) «مُنفَذةً في الخادم» زوراً
// فتختلّ ‎_uiOnlyBaseline‎ (tables_add_items واجهيةٌ فقط في خط الأساس المدقَّق).
library;

import 'permission_codes.dart';

const String kLiteWaiterPermission = PermissionCodes.tablesAddItems;
