# فحص الشاشات التي تفترض عرض النافذة بدل قيود الحاوية (2026-11-20)

الغرض: بعد طيّ القائمة (200→56) أو إخفائها (→0) يتغيّر عرض منطقة المحتوى
فوراً. أي شاشة تقرأ `MediaQuery` لعرضٍ تفترضه عرضَ المحتوى تُخطئ. **سُجّلت ولم
تُصلَح** (بحسب المهمة). المسح: `MediaQuery.of(context).size` و`MediaQuery.sizeOf`
تحت `lib/presentation` (13 موضعاً، قراءة نصّية فقط).

## مخالفات عرضية (تقسم على عرض النافذة وتُراد لعرض الحاوية)
| الملف | السطر | الأثر |
|---|---|---|
| `lib/presentation/pos_picpos/screens/picpos_pos_screen.dart` | 444 | سحب مقسّم السلة يقسم `delta.dx` على عرض النافذة؛ بعد الطيّ/الإخفاء تنحرف نسبة السحب |
| `lib/presentation/pos/screens/pos_main_screen.dart` | 386 | نفس العيب في شاشة البيع القديمة |

## يحتاج مراجعة بشرية
| الملف | السطر | ملاحظة |
|---|---|---|
| `lib/presentation/pos/widgets/product_pricing_inquiry.dart` | 163 | `screenWidth` لعرض حوار؛ سليم إن كان حواراً فوق كل شيء |
| `lib/presentation/template_editor_picpos/widgets/editor_canvas_interaction_layer.dart` | 781 | لم أتحقق هل `size` يُستعمل عرضاً للمحتوى |

## سليم (ارتفاع أو حوار/لوحة منبثقة)
`modifier_selection_dialog.dart:255`، `help_panel_overlay.dart:89`، `searchable_dropdown.dart:160`،
`table_log_sheet.dart:50`، `picpos_dialog.dart:182`، `touch_keyboard_overlay.dart:45`،
`template_editor_picpos_screen.dart:218,257`، `template_library_picpos_screen.dart:253`.

## الفاتورة A4
`lib/presentation/invoice_form_picpos` خارج نطاقي (عامل آخر). وفق
`invoice_layout_code_verification.md` نقاط الانكسار فيها عبر `LayoutBuilder`، ولم أعد فحصها.
الفاتورة تُفتح اليوم بـ`showGeneralDialog` فوق القائمة، فلا تتأثر بالطيّ إلا إن نُقلت لمنطقة المحتوى.
