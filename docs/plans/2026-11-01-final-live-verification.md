# التحقق الحي النهائي — مراحل 1ب و2 و3

تاريخ التنفيذ: 2026-11-01. التطبيق: `D:\qa\ui_audit\app`; البيانات المعزولة: `D:\qa\ui_audit\data`; استعلامات قاعدة الاختبار المسموحة: `127.0.0.1:56000` فقط. لم يُعدّل الكود أو قاعدة البيانات؛ ستُسجّل تغييرات بيانات الاختبار التي تنتج من التدفقات الحية كأثر اختبار.

## قائمة التحقق والدليل

- [ ] 1 تعديل فاتورة بعد إصلاح المسار الحي — بانتظار التنفيذ.
- [ ] 2 رفض تعديل فاتورة عليها مرتجع — بانتظار التنفيذ.
- [ ] 3 رفض التحصيل الزائد/السالب وقبول الصحيح — بانتظار التنفيذ.
- [ ] 4 صلاحيات إقفال الفترة لمدير النظام — بانتظار التنفيذ.
- [ ] 5 نهاية السنة المالية — بانتظار التنفيذ.
- [ ] 6 المركز المالي وقائمة الدخل — بانتظار التنفيذ.
- [ ] 7 السماح بالبيع بالسالب — بانتظار التنفيذ.
- [ ] 8 فحص حوار إغلاق الوردية — بانتظار التنفيذ.

## سجل نقاط التفتيش

- [2026-11-01 21:27] مانع الدخول: بعد Start-App وClick 940 633 وKeys admin123 ثم Keys {ENTER} ظهرت الرسالة الحرفية «كلمة المرور غير صحيحة (4 محاولات متبقية)». لم أكرر تخمين كلمة المرور حفاظاً على الحساب. لم يبدأ أي اختبار أو تغيير بيانات.
## نتيجة البنود

- [ ] 1 — لم يُنفذ: مانع الدخول أعلاه؛ لا بيانات بيع أو قيود جديدة.
- [ ] 2 — لم يُنفذ: يتطلب الدخول وإنشاء فاتورة ومرتجع.
- [ ] 3 — لم يُنفذ: يتطلب الدخول إلى تدفق سند القبض.
- [ ] 4 — لم يُنفذ: يتطلب الدخول إلى شاشة السنة المالية؛ لا إقفال فترة.
- [ ] 5 — لم يُنفذ: لم يُشغّل استعلام fiscal_years.
- [ ] 6 — لم تُفتح القوائم المالية ولم تُشغّل استعلامات الأستاذ.
- [ ] 7 — لم تُفتح إعدادات المخزون ولم تُجرّب عملية بيع.
- [ ] 8 — لم يُفتح حوار إغلاق الوردية.

## الدليل والنتيجة

- Start-App ثم Shot: `shot ok=True 1920x1080 -> D:\qa\ui_audit\shots\p2-login.png`.
- Click 940 633 ثم Shot: `shot ok=True 1920x1080 -> D:\qa\ui_audit\shots\p2-login-field.png`.
- Keys 'admin123' ثم Shot: `shot ok=True 1920x1080 -> D:\qa\ui_audit\shots\p2-login-typed.png`.
- Keys '{ENTER}' ثم Shot: `shot ok=True 1920x1080 -> D:\qa\ui_audit\shots\p2-home.png`؛ نص الواجهة «كلمة المرور غير صحيحة (4 محاولات متبقية)».
- أُغلق التطبيق باستدعاء Stop-App؛ استعلام Get-Process PicPos اللاحق لم يُخرج عملية (رمز 1 لعدم وجود نتائج).
- لم تُشغّل SQL ولم يُمس أي منفذ/قاعدة بيانات. لم يحدث أي تغيير في الكود.
- حُفظت لقطة الرفض في `docs/plans/audit_ui_shots_2026-11-01_r4/p2-login-rejected.png`.
- المانع: بيانات الدخول المحددة رُفضت؛ لم أكرر المحاولة كي لا أخاطر بقفل الحساب. يلزم توفير بيانات دخول صالحة ثم إعادة التحقق. لا يوجد تراجع مطلوب.

CHECKLIST: 0/8

- [2026-11-01 21:54] Checkpoint 1/8: تسجيل الدخول نجح بعد التحقق من نص كلمة المرور؛ أنشئت SINV-3 بقيمة 13.98 (كمية 2) وعدلت إلى كمية 3. القيود id=5 أصلي و6 reversal و7 sale؛ تكلفة جديدة 16.78، current_stock من 0 إلى -1، وحركات edit_reversal/edit_adjustment ظهرت. ledger يطابق الرصيد للحسابات الأربعة. اللقطات p2-r4-sale-paid.png وp2-r4-edit-saved-retry.png.
- [2026-11-01 22:22] Checkpoint 2/8 FAILED: invoice SINV-5 for كريم was partially returned by quantity 1 and finalized (toast: تم حفظ مرتجع فاتورة SINV-5). Edit form accepted quantity 2; save closed successfully, contrary to expected refusal. journal_entries count increased from 9 to 11; latest ids 10 sales_return, 11 reversal, 12 sale. Follow-up query error exactly: ERROR: column reference_number does not exist. No cleanup attempted to preserve test evidence.
- [2026-11-01 22:45] Checkpoint 5/8: SQL fiscal_years returned id=1 end 2026-12-31 21:59:59+00 and id=2 end 2026-12-30 22:00:00+00; to_timestamp confirms year 1 ends at local-day end, year 2 ends at local midnight start of Dec 31. Period rows all open; screen search for السنة المالية and الفترات returned no menu results.
- [2026-11-01 23:06] Checkpoint 4/8: users shows admin id=1, role_id=1, active/unlocked. UI close November 2026 succeeded (toast تم إقفال فترة نوفمبر 2026); accounting_periods id=11 briefly is_closed=t closed_by=1. UI reopen succeeded (toast تم إعادة فتح فترة نوفمبر 2026); requery confirms is_closed=f. Latest activity_logs id=132 records close by user_id=1; no reopen entry appeared in latest query.
- [2026-11-01 23:16] Checkpoint 6/8: ميزانية عمومية UI 2026-11-01: إجمالي الأصول 26.55، الالتزامات 0.00، حقوق الملكية 26.55 (صافي أرباح دوري 26.55). قائمة الدخل لنفس التاريخ: إيرادات صافية 55.92، تكلفة مبيعات 44.74، مجمل ربح 11.18، مصروفات تشغيل 0، صافي ربح 11.18. Ledger accounts: assets 26.55, liabilities 0.00; accounts 111-00001=146.79, 1111=-48.93, 1121=34.95, 1136=-106.26. اختلاف ربح الميزانية 26.55 مقابل ربح قائمة الدخل 11.18 = 15.37.
- [2026-11-01 23:31] Checkpoint 7/8 FAILED: enable_negative_sales=false; no product satisfies allow_negative_sale=false and current_stock<=0 (SQL count 0). With product 179 (stock -6, per-product allow_negative_sale=true), UI added item and finalized sale SINV-7 despite global false. Current stock became -7; journal entry id=14 posted cash 6.99, revenue 6.99, COGS 5.59 and inventory credit 5.59. Setting remains false; no setting changed. Thus global-disabled default does not reject this candidate; per-product false case unavailable.
- [2026-11-01 23:38] Checkpoint 8/8: فُتحت نافذة إغلاق الوردية وعُرضت المطابقة دون الإغلاق. ظهرت عبارة إجمالي المدفوعات من الصندوق مع القيمة -55.92، وشرائح العدّ تُظهر فواتير بيع: 7 ومرتجعات: 2. النص الأبيض على اللوحة الداكنة مقروء، لكن الخط صغير؛ النافذة نفسها بيضاء في الوضع الداكن. اللقطة p2-r4-shift-close-reconciliation.png. أُلغي الحوار وبقيت الوردية مفتوحة.