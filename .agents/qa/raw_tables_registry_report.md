# سجل الجداول الخام واختبار التطابق (الفحص 13، v9 §4-أ)

> الرأس: `744ebdb1` على `feat/invoice-designer-phase1-20261108`، جلسة 2026-12-07. لا commit ولا push.
> القطع الثلاث: (1) `lib/data/database/raw_tables_registry.dart` (28,971 بايتاً من سقف 30,720) · (2) `test/structural/raw_tables_registry_test.dart` · (3) `test/integration_pg/raw_tables_parity_pg_test.dart`. ولم يُعدَّل أي ملف `lib` قائم، ولا `database_pg_parity.dart`، ولا `database_startup.dart`.

## 0) الخلاصة

- السجل يصف **52 جدولاً خاماً فعّالاً** (تُقارَن) و**11 `retired`** (لا تُقارَن). كل الفعّالة تطابق `PRAGMA table_info/index_list` على SQLite، وعلى PostgreSQL 18.4 الحقيقي (`information_schema` + `pg_constraint` + `pg_indexes`)، وأعمدتُها على المحرّكين متطابقة أسماءً وأنواعاً مباشرةً (توأم المحرّكين، دون المرور بالسجل).
- **لم يظهر جدول خام يختلف شكله بين SQLite وPG.** ظهر عيبان في القوائم (DEFECT-250 و251).
- الاختبار البنيوي يجعل أي `CREATE TABLE IF NOT EXISTS <اسم>` جديد في `lib/` يفشل ما لم يكن في السجل أو Drift: شرط «لا جدول خام قبل السجل» صار مفروضاً.
- **الأمر الذي تشغّل به اختبار PG** في §6.

## 1) الجرد الكامل (63 جدولاً: 52 active + 11 retired)

طريقة الجرد: `git grep -n "CREATE TABLE IF NOT EXISTS" -- lib` (130 سطراً، 83 اسماً جدولياً مميّزاً = 26 Drift + 52 خاماً فعّالاً + 5 ميتة)؛ استُبعد 26 جدولاً لها صنف Drift أيضاً (يكرّر فيها الكود DDL خاماً احتياطاً: `settings` و`regions` و`budgets`…)؛ وأُضيف ما في `rawSqlManagedTables` (44). ثم أُنشئ كل جدول بالمسار الحقيقي على SQLite في الذاكرة (`AppDatabase.forTesting()` ثم الدوال الكسولة) وقُرئ `PRAGMA` فهو **مصدر الأعمدة والافتراضيات والفهارس**؛ وأنواع PG (BIGINT/BOOLEAN/DOUBLE) من نسخة PG في المصدر ثم صُحِّحت بالمقارنة على PG الحقيقي (انظر §3). كلها «خام»: لا واحد منها في `allTables` (180 صنفاً).

| # | الجدول | أعمدة | أين يُنشأ | الإنشاء | v | الحالة | في rawSqlManagedTables | الأعمدة |
|---|---|---|---|---|---|---|---|---|
| 1 | `admin_device_keys` | 7 | `services/admin_commands/admin_device_keys.dart AdminDeviceKeys.ensureSchema` | lazy | — | active | لا | device_id, user_global_id, public_key, fingerprint, verified_at, revoked_at, source |
| 2 | `butchery_order_lines` | 13 | `daos/manufacturing_v180_dao.dart ensureManufacturingV180Schema` | boot | 180 | active | نعم | id, order_id, output_product_id, actual_weight, allocated_cost, unit_cost, is_by_product, sale_price +sync5 |
| 3 | `butchery_orders` | 24 | `daos/manufacturing_v180_dao.dart ensureManufacturingV180Schema` | boot | 180 | active | نعم | id, order_number, template_id, carcass_product_id, warehouse_id, carcass_quantity, carcass_weight, carcass_total_cost, weight_unit, status, output_weight, loss_weight, loss_percent, variance_percent, variance_flag, notes, posted_at, reversed_at, created_at +sync5 |
| 4 | `butchery_template_lines` | 12 | `daos/manufacturing_v180_dao.dart ensureManufacturingV180Schema` | boot | 180 | active | نعم | id, template_id, output_product_id, expected_yield_percent, is_by_product, valuation_price, unit +sync5 |
| 5 | `butchery_templates` | 10 | `daos/manufacturing_v180_dao.dart ensureManufacturingV180Schema` | boot | 180 | active | نعم | id, carcass_product_id, name, valuation_method, variance_threshold_percent +sync5 |
| 6 | `cloud_sync_documents` | 13 | `cloud_sync_schema.dart ensureCloudSyncSchema` | boot | 187 | active | لا | id, global_id, kind, cloud_number, status, desktop_ref, desktop_number, reason, attempts, retry_requested, payload, created_at, updated_at |
| 7 | `distribution_areas` | 12 | `distribution_model_schema.dart ensureDistributionModelSchema` | boot | 185 | active | نعم | id, name, code, boundary, branch_id, is_active, created_at +sync5 |
| 8 | `employee_allowances` | 12 | `hr_core_schema.dart ensureHrCoreSchema` | boot | 191 | active | نعم | id, employee_id, name, amount, amount_type, is_active, created_at +sync5 |
| 9 | `employee_documents` | 14 | `hr_core_schema.dart ensureHrCoreSchema` | boot | 191 | active | نعم | id, employee_id, doc_type, doc_number, issue_date, expiry_date, file_path, notes, created_at +sync5 |
| 10 | `employee_history` | 14 | `hr_core_schema.dart ensureHrCoreSchema` | boot | 191 | active | نعم | id, employee_id, event_type, event_date, from_value, to_value, notes, user_id, created_at +sync5 |
| 11 | `field_expense_categories` | 12 | `field_expense_schema.dart ensureFieldExpenseSchema` | boot | 194 | active | لا | id, name, name_en, account_code, sort_order, is_active, created_at +sync5 |
| 12 | `hr_advance_repayments` | 17 | `hr_payroll_schema.dart ensureHrPayrollSchema` | boot | 193 | active | نعم | id, advance_id, employee_id, amount, repay_date, source, payroll_run_id, payroll_line_id, safe_transaction_id, notes, created_by, created_at +sync5 |
| 13 | `hr_attendance_days` | 17 | `hr_attendance_schema.dart ensureHrAttendanceSchema` | boot | 192 | active | نعم | id, employee_id, work_date, check_in, check_out, mark, source, leave_request_id, notes, edit_reason, edited_by, created_at +sync5 |
| 14 | `hr_commission_plans` | 14 | `hr_payroll_schema.dart ensureHrPayrollSchema` | boot | 193 | active | نعم | id, name, employee_id, sales_rate, collections_rate, tiers, category_rates, is_active, created_at +sync5 |
| 15 | `hr_departments` | 13 | `hr_core_schema.dart ensureHrCoreSchema` | boot | 191 | active | نعم | id, name, name_en, code, parent_id, manager_employee_id, is_active, created_at +sync5 |
| 16 | `hr_employee_advances` | 23 | `hr_payroll_schema.dart ensureHrPayrollSchema` | boot | 193 | active | نعم | id, employee_id, kind, amount, issue_date, installments, installment_amount, start_year, start_month, status, safe_transaction_id, journal_entry_id, book_id, book_number, notes, legacy_ref, created_by, created_at +sync5 |
| 17 | `hr_job_titles` | 11 | `hr_core_schema.dart ensureHrCoreSchema` | boot | 191 | active | نعم | id, name, name_en, department_id, is_active, created_at +sync5 |
| 18 | `hr_leave_entitlements` | 15 | `hr_attendance_schema.dart ensureHrAttendanceSchema` | boot | 192 | active | نعم | id, employee_id, leave_type_id, year, opening_days, opening_locked, accrued_days, entitlement_override, used_days, created_at +sync5 |
| 19 | `hr_leave_requests` | 19 | `hr_attendance_schema.dart ensureHrAttendanceSchema` | boot | 192 | active | نعم | id, employee_id, leave_type_id, start_date, end_date, days, status, reason, attachment_path, requested_by, decided_by, decided_at, decision_note, created_at +sync5 |
| 20 | `hr_leave_types` | 16 | `hr_attendance_schema.dart ensureHrAttendanceSchema` | boot | 192 | active | نعم | id, code, name, name_en, is_paid, yearly_days, carry_over_max, requires_attachment, accrual, is_active, created_at +sync5 |
| 21 | `hr_payroll_adjustments` | 19 | `hr_payroll_schema.dart ensureHrPayrollSchema` | boot | 193 | active | نعم | id, employee_id, kind, amount, period_year, period_month, reason, status, decided_by, decided_at, payroll_run_id, legacy_ref, created_by, created_at +sync5 |
| 22 | `hr_payroll_items` | 22 | `hr_payroll_schema.dart ensureHrPayrollSchema` | boot | 193 | active | نعم | id, run_id, line_id, employee_id, kind, code, label, amount, quantity, rate, account_key, is_manual, reason, ref_type, ref_id, created_by, created_at +sync5 |
| 23 | `hr_payroll_lines` | 23 | `hr_payroll_schema.dart ensureHrPayrollSchema` | boot | 193 | active | نعم | id, run_id, employee_id, branch_id, department_id, basic_salary, paid_days, period_days, gross, deductions, net, employer_cost, paid_amount, payment_status, payment_method, safe_transaction_id, paid_at, created_at +sync5 |
| 24 | `hr_payroll_runs` | 35 | `hr_payroll_schema.dart ensureHrPayrollSchema` | boot | 193 | active | نعم | id, period_year, period_month, period_from, period_to, branch_id, department_id, status, journal_entry_id, reversal_journal_entry_id, total_gross, total_deductions, total_net, total_employer, total_paid, employee_count, is_legacy, notes, created_by, reviewed_by, approved_by, posted_by, posted_at, reversed_by, reversed_at, reversal_reason, created_at, rejection_reason, rejected_by, rejected_at +sync5 |
| 25 | `hr_payroll_settings` | 9 | `hr_payroll_schema.dart ensureHrPayrollSchema` | boot | 193 | active | نعم | id, setting_key, setting_value, created_at +sync5 |
| 26 | `hr_public_holidays` | 10 | `hr_attendance_schema.dart ensureHrAttendanceSchema` | boot | 192 | active | نعم | id, holiday_date, name, name_en, created_at +sync5 |
| 27 | `hr_salary_components` | 18 | `hr_payroll_schema.dart ensureHrPayrollSchema` | boot | 193 | active | نعم | id, name, name_en, kind, calc, amount, formula, department_id, is_active, taxable, insurable, sort_order, created_at +sync5 |
| 28 | `hr_shift_assignments` | 13 | `hr_attendance_schema.dart ensureHrAttendanceSchema` | boot | 192 | active | نعم | id, employee_id, shift_id, effective_from, effective_to, notes, user_id, created_at +sync5 |
| 29 | `hr_shifts` | 16 | `hr_attendance_schema.dart ensureHrAttendanceSchema` | boot | 192 | active | نعم | id, name, name_en, start_minute, end_minute, break_minutes, grace_late_minutes, days_off, overtime_after_minutes, is_active, created_at +sync5 |
| 30 | `lan_branch_terminal_codes` | 4 | `lan_pairing_schema.dart ensureLanPairingSchema` | boot | 181 | active | لا | branch_id, terminal_code, device_id, assigned_at |
| 31 | `lan_paired_devices` | 12 | `lan_pairing_schema.dart ensureLanPairingSchema` | boot | 181 | active | لا | device_id, name, paired_at, last_seen_at, last_seen_ip, revoked, legacy_seen, device_kind, branch_id, terminal_code, terminal_id, last_client_schema |
| 32 | `location_stock` | 13 | `warehouse_locations_schema.dart ensureWarehouseLocationsSchema` | boot | 200 | active | نعم | id, global_id, product_id, warehouse_id, location_id, batch_id, quantity, reserved_quantity, updated_at, last_modified_at, deleted_at, origin_client_id, row_version |
| 33 | `m1_pos_hold_events` | 7 | `m1_pos_holds_schema.dart ensureM1PosHoldsSchema` | boot | — | active | لا | id, hold_global_id, branch_id, actor_user_id, event_type, reason, occurred_at |
| 34 | `m1_pos_holds` | 15 | `m1_pos_holds_schema.dart ensureM1PosHoldsSchema` | boot | — | active | لا | id, global_id, branch_id, owner_user_id, payload_json, status, created_at, expires_at, version, lock_token, lock_owner, lock_expires_at, origin_hold_id, updated_at, cancelled_reason |
| 35 | `m1_pos_shift_open_claims` | 7 | `m1_pos_shift_operations_schema.dart ensureM1PosShiftOperationsSchema` | boot | — | active | لا | actor_user_id, branch_id, shift_global_id, terminal_id, device_id, closing_operation_id, claimed_at |
| 36 | `m1_pos_shift_operations` | 15 | `m1_pos_shift_operations_schema.dart ensureM1PosShiftOperationsSchema` | boot | — | active | لا | operation_id, operation_type, actor_user_id, branch_id, terminal_id, device_id, shift_global_id, request_hash, execution_token, phase, outcome, response_json, created_at, updated_at, completed_at |
| 37 | `modifier_groups` | 13 | `database_misc_dao_methods.dart ensureModifierTables` | lazy | 70 | active | نعم | id, name, type, min_select, max_select, is_required, is_active, sort_order, global_id, last_modified_at, deleted_at, origin_client_id, row_version |
| 38 | `modifier_items` | 12 | `database_misc_dao_methods.dart ensureModifierTables` | lazy | 70 | active | نعم | id, group_id, name, extra_price, is_default, is_active, sort_order, global_id, last_modified_at, deleted_at, origin_client_id, row_version |
| 39 | `party_dedup_suspects` | 10 | `reservation_parties_schema.dart ensureReservationPartiesSchema` | boot | 196 | active | لا | id, new_party_id, existing_party_id, name, new_phone, existing_phone, reason, source, status, created_at |
| 40 | `product_locations` | 11 | `warehouse_locations_schema.dart ensureWarehouseLocationsSchema` | boot | 200 | active | نعم | id, global_id, product_id, warehouse_id, location_id, is_primary, created_at, last_modified_at, deleted_at, origin_client_id, row_version |
| 41 | `product_modifier_groups` | 9 | `database_misc_dao_methods.dart ensureModifierTables` | lazy | 70 | active | نعم | id, product_id, modifier_group_id, sort_order, global_id, last_modified_at, deleted_at, origin_client_id, row_version |
| 42 | `remote_commands` | 8 | `remote_commands_schema.dart ensureRemoteCommandsSchema` | boot | — | active | لا | command_id, type, user_global_id, status, payload_json, result_json, rejection_reason, executed_at |
| 43 | `rep_resources` | 10 | `distribution_model_schema.dart ensureDistributionModelSchema` | boot | 185 | active | نعم | id, employee_id, van_warehouse_id, custody_safe_id, created_at +sync5 |
| 44 | `return_drafts` | 27 | `return_drafts_schema.dart ensureReturnDraftsSchema` | boot | 189 | active | نعم | id, kind, status, original_invoice_id, party_id, branch_id, warehouse_id, reason, reason_category, lines_json, is_full_return, is_damaged, subtotal, tax, total, settlement, posted_number, posted_at, user_id, created_at, updated_at, rejection_reason +sync5 |
| 45 | `route_customers` | 12 | `distribution_model_schema.dart ensureDistributionModelSchema` | boot | 185 | active | نعم | id, route_id, customer_id, sequence, effective_from, effective_to, created_at +sync5 |
| 46 | `route_rep_history` | 11 | `distribution_model_schema.dart ensureDistributionModelSchema` | boot | 185 | active | نعم | id, route_id, rep_employee_id, effective_from, effective_to, created_at +sync5 |
| 47 | `voucher_book_leaves_cancelled` | 11 | `voucher_books_schema.dart ensureVoucherBooksSchema` | boot | 184 | active | نعم | id, book_id, number, reason, cancelled_at, user_id +sync5 |
| 48 | `voucher_books` | 18 | `voucher_books_schema.dart ensureVoucherBooksSchema` | boot | 184 | active | نعم | id, book_type, prefix, label, range_from, range_to, next_number, holder_employee_id, holder_user_id, branch_id, status, notes, created_at +sync5 |
| 49 | `warehouse_locations` | 19 | `warehouse_locations_schema.dart ensureWarehouseLocationsSchema` | boot | 200 | active | نعم | id, global_id, warehouse_id, aisle, rack, shelf, bin_code, barcode, is_default, is_active, created_at, last_modified_at, deleted_at, origin_client_id, row_version, name, notes, parent_id, location_type |
| 50 | `wh_mobile_doc_events` | 9 | `wh_mobile_docs_schema.dart ensureWhMobileDocsSchema` | lazy | — | active | لا | id, command_id, doc_id, action, actor_user_id, device_id, payload_hash, result_json, at |
| 51 | `wh_mobile_doc_lines` | 15 | `wh_mobile_docs_schema.dart ensureWhMobileDocsSchema` | lazy | — | active | لا | id, doc_id, line_global_id, product_id, qty_base, location_id, batch_number, expiry_date, condition, po_item_id, pass, observed_at, counter_user_id, unit_cost, extra_json |
| 52 | `wh_mobile_docs` | 19 | `wh_mobile_docs_schema.dart ensureWhMobileDocsSchema` | lazy | — | active | لا | id, global_id, kind, state, warehouse_id, to_warehouse_id, ref_type, ref_id, reason, created_by, device_id, approved_by, approved_at, posted_ref_type, posted_ref_id, row_version, created_at, updated_at, data_json |
| 53 | `__schema` | 0 | `لا DDL في lib/: ينشئه مشغّل drift_postgres على PG وحده` | none | — | retired | نعم | — |
| 54 | `booking_reminders` | 0 | `صنف Drift أُزيل في v201 (schema_v201.dart)` | none | — | retired | نعم | — |
| 55 | `booking_resources` | 0 | `صنف Drift أُزيل في v201 (schema_v201.dart)` | none | — | retired | نعم | — |
| 56 | `booking_services` | 0 | `صنف Drift أُزيل في v201 (schema_v201.dart)` | none | — | retired | نعم | — |
| 57 | `bookings` | 0 | `صنف Drift أُزيل في v201 (schema_v201.dart)` | none | — | retired | نعم | — |
| 58 | `period_account_summaries` | 8 | `migrations/epoch_3_v081_v093.dart (from < 83)` | upgrade | 83 | retired | لا | id, account_id, year, month, total_debit, total_credit, net_balance, updated_at |
| 59 | `pricing_rules` | 1 | `migrations/epoch_2.dart (from < 69)` | upgrade | 69 | retired | لا | id |
| 60 | `sync_logs` | 7 | `migrations/epoch_2.dart (from < 60)` | upgrade | 60 | retired | لا | id, table_name, record_id, operation, payload, status, created_at |
| 61 | `table_reservations` | 0 | `صنف Drift أُزيل في v201 (schema_v201.dart)` | none | — | retired | نعم | — |
| 62 | `warehouse_transfer_items` | 1 | `migrations/epoch_2.dart (from < 63)` | upgrade | 63 | retired | لا | id |
| 63 | `warehouse_transfers` | 1 | `migrations/epoch_2.dart (from < 63)` | upgrade | 63 | retired | لا | id |

- «الإنشاء»: `boot` عند فتح AppDatabase · `lazy` عند أول استعمال بالدالة المسمّاة (ثلاثة: `ensureModifierTables` و`ensureWhMobileDocsSchema` و`AdminDeviceKeys.ensureSchema`) · `upgrade` ترحيل قديم فقط · `none` لا DDL. والاختبار يثبّت `boot`/`lazy` فعلاً (يفشل إن ادّعى السجل `boot` لجدول لا يوجد بعد الإقلاع).
- `retired`: خمسة حجوزات (صنف Drift أُزيل في v201، اسمها في القائمة)، و`__schema` (جدول يُنشئه مشغّل `drift_postgres` على PG وحده: `pg_database.dart:202`؛ ليس DDL المشروع)، وخمسة ميتة من ترحيلات epoch (DEFECT-251).
- `since`: من تعليقات رأس كل ملف (`v180` وما بعد)؛ `—` = لا إصدار (جدول خام بلا هجرة: `m1_pos_*` و`remote_commands` و`wh_mobile_*` و`admin_device_keys`).
- **مقصور على الجداول**: الأعمدة الخام على جداول Drift (`products.tax_exempt`…) ليست في هذا السجل؛ DEFECT-246 (جرد مواضع الحلقة) يبقى مفتوحاً.

## 2) التناقضات (عيوب بأرقام)

| العيب | ما هو |
|---|---|
| **DEFECT-250** (S4) | 14 جدولاً خاماً فعّالاً غائبة عن `rawSqlManagedTables` (`cloud_sync_documents`، `field_expense_categories`، `lan_*` ×2، `m1_pos_*` ×4، `party_dedup_suspects`، `remote_commands`، `wh_mobile_*` ×3، `admin_device_keys`). أثرها `PG-PARITY-EXTRA` فقط. |
| **DEFECT-251** (S4) | 5 جداول epoch ميتة (`sync_logs`، `warehouse_transfers` ×2، `pricing_rules`، `period_account_summaries`) تبقى على التنصيبات المرقّاة. |

وما لم يُعدّ عيباً (والسبب):
- `__schema` في القائمة بلا DDL في `lib`: ينشئه مشغّل `drift_postgres` (فهو «خام» فعلاً لكنه ليس لنا).
- أسماء الحجوزات الخمسة في القائمة بلا DDL: مقصود (تعليق في القائمة: تُرفع عند الإسقاط المؤجَّل §7-ب).
- `lan_paired_devices` و`return_drafts` و`warehouse_locations` يُضاف إليها أعمدة بـ`ALTER` بعد `CREATE` (`terminal_id`، `last_client_schema`، `rejection_reason`، `location_type`، `parent_id`، `name`، `notes`): الشكل النهائي واحد على المحرّكين، لكن `CREATE` وحده لا يصف الجدول؛ السجل يصف الشكل النهائي.
- لا جدول في `lib/` يُنشأ بـ`CREATE TABLE IF NOT EXISTS` عبر اسم مُستكمَل (`CREATE …  (`): الماسح لا يراه (فجوة معروفة، §7).

## 3) ما كشفه التشغيل على PG الحقيقي (قبل التثبيت)

أول تشغيل على PG 18.4 أسقط السجل المولَّد من ثلاثة أوجه، وكلها أخطاء في توليدي لا في الكود؛ صُحِّحت وأُعيد التشغيل:
- `hr_attendance_days.check_in/check_out` وُسما `integer` وهما `bigint` على PG (محلّل DDL عندي اعتبر `check_in` كلمة `CHECK`).
- `modifier_*` و`product_modifier_groups`: `last_modified_at` و`deleted_at` `bigint` على PG (يضيفهما `database_pg_sync_infra.dart:107` بـ`ALTER … BIGINT`) و`INTEGER` على SQLite.
- خمسة فهارس فريدة **جزئية** (`WHERE deleted_at IS NULL`): `idx_hr_attendance_days_unique`، `idx_hr_leave_entitlements_unique`، `idx_hr_payroll_lines_unique`، `idx_hr_payroll_settings_key`، `idx_hr_public_holidays_date`؛ صار للفهرس علم `*` (جزئي) يقارنه الاختبار على المحرّكين.
- `modifier_items.extra_price` على PG `real` (float4) لا `double precision` (`REAL` الصريح): الجدول يقبل الاثنين للنوع المنطقي `real`. ملاحظة للمنفِّذ لا عيب (دقة عشرية أقل من بقية الأعمدة الحقيقية).

## 4) توصية: نقل الإنشاء إلى السجل لاحقاً؟

**لا يُنصح الآن، ولا يلزم لـ202.** يبقى السجل وصفاً يحرسه الاختبار؛ والجداول الجديدة (≈23) تُنشأ بالنمط القائم (`ensure…Schema` بنسختين) ثم تُسجَّل في الالتزام نفسه.
لو نُقل الإنشاء لاحقاً (مولِّد DDL من `RawTableSpec`) فالمخاطر:
- السجل لا يحمل: المفاتيح الخارجية (`REFERENCES … ON DELETE CASCADE`)، وقيود `CHECK`، ونص شرط الفهرس الجزئي، ولا `ALTER … TYPE BIGINT` العلاجية في `lan_pairing_schema.dart`، ولا ترتيب `CREATE` ← `ALTER` ← فهرس. توليد DDL منه يتطلب توسيعه أولاً.
- قاعدة «الأسبق يفوز» في `CREATE TABLE IF NOT EXISTS` (حادثة `modifier_groups` المسجَّلة في `database_pg_sync_infra.dart`): تغيير ترتيب الإنشاء قد يبدّل شكل جدول على تنصيبة قائمة بصمت.
- `database_startup.dart` على 315 بايتاً من سقفه، و**السجل نفسه على 28,971 من 30,720**: الجداول الـ23 الجديدة تحتاج ≈9–10 KB فتتجاوز السقف. القرار لك لا لي: تقسيم السجل بحسب المجموعة (ملف لكل مجموعة: HR والتكلفة والدفع…) مع إبقاء `kRawTableRegistry` مجمِّعاً، أو تسجيل الملف في `file_size_baseline.txt` (ممنوع عليّ هنا).

## 5) الاختبارات

**`test/structural/raw_tables_registry_test.dart`** (11 اختباراً، يعمل في البوابة العادية):
1. أسماء السجل فريدة، وصيغتها سليمة، ولا عمود مكرر، ولكل active مفتاح أساسي.
2. السجل مرتَّب بالاسم داخل المجموعتين.
3. `created` يسمّي ملفاً موجوداً يحوي `CREATE TABLE IF NOT EXISTS <الاسم>` فعلاً.
4. التوقيت: `boot` موجود بعد الإقلاع، و`lazy` غائب قبل دالته.
5. **التطابق على SQLite**: لكل active: أسماء الأعمدة (الفروق باسم `جدول.عمود`)، التقارب (`BIGINT`/`BOOLEAN` ← INTEGER)، `notnull`، `pk`، الافتراضي (`now` ↔ `strftime`)، الفهارس الصريحة (الاسم والأعمدة والفرادة والجزئية)، وقيود UNIQUE.
6. كل جدول خام موجود على SQLite بعد الإقلاع والدوال الكسولة موجود في السجل.
7. لا جدول في السجل له صنف Drift (`allTables`).
8. `rawSqlManagedTables` (44، تُقرأ من نص `database_pg_parity.dart` دون تعديل `lib`) ⊆ السجل؛ والسجل ⊆ القائمة ∪ `_notInManagedList` (19 اسماً مسمّى = DEFECT-250/251)، ويفشل عند أي استثناء زالت حاجته.
9. **الماسح**: كل `CREATE TABLE IF NOT EXISTS <اسم> (` في `lib/` (بلا أسطر التعليق) في السجل أو Drift أو `_scanExemptions` (فارغة).
10. **اختبار الاختبار**: يضيف في الاختبار نفسه ملفاً افتراضياً فيه جدول خام بلا سجل فيُبلَّغ بالاسم، ثم يُسجَّل فلا يُبلَّغ، وتعليق فيه الاسم لا يُبلَّغ، ثم الحالة الحقيقية نظيفة.
11. `raw-table|…|*` الثلاثة والعشرون في `tool/data/raw_columns_expected.txt` كلها إما في السجل أو في `_plannedNotCreated` (23 اسماً)؛ ويفشل إن صار أحدها في السجل ولم يُحذف من «المخطَّط».

**`test/integration_pg/raw_tables_parity_pg_test.dart`** (4 اختبارات، وسم `pg`):
1. السجل ↔ PG: أسماء وأنواع (جدول الترجمة نصاً في أعلى الملف ومصدره: مرجع PostgreSQL `information_schema.columns.data_type` واصطلاح `_hrAttendancePostgresCreate`) وNULL والافتراضي.
2. السجل ↔ PG: المفتاح الأساسي والفهارس الصريحة (الاسم/الأعمدة/الفرادة/الجزئية) وقيود UNIQUE (القيد أو فهرس فريد مكافئ).
3. **توأم المحرّكين**: أعمدة PG = أعمدة SQLite لكل جدول (قاعدة SQLite في الذاكرة في الملف نفسه، دون السجل).
4. جداول PG بلا Drift ولا سجل: تُطبَع للعلم (النتيجة `[]`).

**الوسم:** `pg` لا `needs_postgres`: كل ملفات `test/integration_pg/*` تحمل `@Tags(['pg'])` ويتخطّاها `dart_test.yaml` افتراضياً؛ `needs_postgres` لـ`test/e2e` و`pg_e2e` (تشغّل خادماً بعملية فرعية). والاتصال بنفس أداة الملفات القائمة `_support/pg_fixture.dart` (`PG_TEST_DSN`).

## 6) أوامر التحقق والنتائج

| الأمر | النتيجة |
|---|---|
| `powershell -NoProfile -File D:\qa\tools\flutter_serial.ps1 dart analyze lib` | 0 أخطاء، 0 تحذيرات (3 infos سابقة، ليس منها ملفاتي) |
| `… dart analyze test` | 0 أخطاء، 0 تحذيرات (336 info سابقة؛ لا شيء في ملفاتي) |
| `powershell -NoProfile -File tool\qa\run_full_gate.ps1 -Target test/structural/raw_tables_registry_test.dart` | +11، exit 0 |
| `… -Target test/structural` | +1081 ~6، exit 0 (يشمل `file_size_ratchet` و`pre_gen_raw_columns_guard`) |
| `… -Target test/integration_pg/raw_tables_parity_pg_test.dart` (بلا PG) | «All tests skipped»، exit 0 (كأخواته) |
| تشغيل PG حقيقي (انظر أدناه) | +4 «All tests passed» (بعد تصحيح §3) |

**الأمر الدقيق لتشغيل اختبار PG** (PG المؤقت 55432، من `D:\PICPOS-ERP`). الملف يمسح مخطط `public` في القاعدة التي يشير إليها الـDSN، فاستعمل قاعدة مؤقتة:
```powershell
(أنشئ قاعدة مؤقتة على عنقود الاختبار 127.0.0.1:55432 بحساب الاختبار المحلي: كلمة المرور في سكربت tool/pg وليست هنا)
$env:PG_TEST_DSN='postgres://<اختبار>:<كلمة-المرور-المحلية>@127.0.0.1:55432/<قاعدة-مؤقتة>'
powershell -NoProfile -File D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\with_sqlcipher.ps1 flutter test test/integration_pg/raw_tables_parity_pg_test.dart --no-pub --tags pg --run-skipped --concurrency=1 --timeout=6m -r expanded
```
أو ضمن `powershell -NoProfile -File tool\pg\run_pg_suite.ps1` (يلتقطه المجلد كله). **ملاحظة أمانة:** جرّبتُه فعلاً بهذا الأمر على قاعدة مؤقتة `picpos_qa_regtest_<ختم>` على 55432 (منفذ مفتوح عند بدء العمل) بحساب `picpos_test` المذكور في `run_pg_suite.ps1`، ثم أسقطتها (`DROP DATABASE … WITH (FORCE)`، والتحقق: 0 سجلاً). لم ألمس 5432/5433 ولا `tool/pg/*` ولا قاعدة `picpos_qa`. السجلات: `D:\qa\logs\raw_tables_pg_20261207_105530.log` (الفشل الأول) و`…_105911.log` و`raw_tables_pg_final_20261207_111108.log` (النجاح +4).

## 7) mutation

- بدّلتُ مؤقتاً في السجل `admin_device_keys.verified_at B` إلى `T`: فشل اختبار SQLite («النوع BIGINT (INTEGER) والسجل text») وفشل اختبار PG («على PG bigint والسجل text»). أُعيد الملف **بالبايت**: SHA-256 قبل وبعد `AC4FF7675EAF8F25512CDD15D6BB6C720579F0347A42187B68006FF015371DEA` (قبل تعديل نص `__schema` اللاحق).
- أضفتُ مؤقتاً `lib/data/database/zz_tmp_unregistered.dart` فيه `CREATE TABLE IF NOT EXISTS zz_new_raw_table`: فشل الماسح باسمه وموضعه، ثم حُذف الملف (`Test-Path` = False).
- وفي الاختبار نفسه «اختبار الاختبار» (§5-10).

## 8) ما لم يتحقق / حدود

- لم أشغّل `run_pg_suite.ps1` ولا بقية `integration_pg` (لا حاجة؛ ملفي وحده شُغّل).
- المقارنة تغطي: الأعمدة (اسم/نوع/NULL/افتراضي/pk) والفهارس الصريحة وقيود UNIQUE. **لا تغطي** المفاتيح الخارجية ولا `CHECK` ولا نص شرط الفهرس الجزئي ولا `ON DELETE`.
- الجداول الخمسة الميتة (`upgrade`) والحجوزات لا تُقارَن (لا تُنشأ على تنصيبة جديدة)؛ أعمدتها في السجل منقولة من DDL المصدر لا من قاعدة حيّة. و`sync_logs.created_at` معلَن `DATETIME` ورُمّز `T` (لا نوع منطقي له).
- الماسح لا يرى DDL بأسماء مُستكمَلة (`CREATE TABLE IF NOT EXISTS $name (`) ولا `CREATE TABLE` بلا `IF NOT EXISTS`؛ فحصتُ الثانية بالبحث فلم أجد في `lib/` غير التعليقات. أنواع الأعمدة من مسار PG: كل ما فوق مُتحقَّق على PG 18.4 فقط؛ لم أجرّب إصداراً آخر.
- `since` تقدير من تعليقات الملفات (غير مرتبط بـ`schemaVersion` برمجياً).
- لم أُشغّل البوابة الكاملة (`-Target test`)؛ شغّلتُ `test/structural` كاملاً فقط.
- ملفات المستخدم غير المتتبَّعة والمعدَّلة (`scale_label_preview.pdf` وغيرها) لم ألمسها. أدواتي المؤقتة خارج المستودع في `D:\qa\` (`gen_registry2.py`، `assemble.py`، `probe_raw_tables.json`).
