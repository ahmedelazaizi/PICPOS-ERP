/// SYNC-001 (audit 2026-10-23) — host-side client-schema handshake.
///
/// Clients announce their local DB schema version in `X-Client-Schema`
/// (stamped by `ServerProxy` / `SyncService`). The host uses it to
///  * refuse clients older than [minSupported] (HTTP 426), so they keep their
///    watermark instead of silently losing rows; and
///  * strip columns added after the client's schema from delta-pull rows
///    ([columnsToStrip]), so an older client's `INSERT OR REPLACE` doesn't fail
///    with "no such column" and drop the whole row.
///
/// A client that sends no header is a pre-handshake build (v195 and older):
/// it is treated as [legacySchema].
class ClientSchemaGate {
  ClientSchemaGate._();

  static const String headerName = 'x-client-schema';

  /// Refusal code (HTTP 426): this device must be upgraded first.
  static const String upgradeRequiredCode = 'client_upgrade_required';

  /// Schema assumed for clients that predate the handshake (3.9.1 = v195).
  static const int legacySchema = 195;

  /// Oldest client schema the host still serves safely.
  static const int minSupported = 195;

  /// The local DB schema of THIS app, set once at client startup (the client
  /// stamps it on every request; null on a pure host ⇒ no header).
  static int? clientSchemaVersion;

  /// Columns introduced by each schema version, per table. Add an entry
  /// whenever a migration adds a column to a SYNCED table.
  static const Map<int, Map<String, Set<String>>> columnsAddedAt = {
    // v196 (`table_reservations.party_id`) سقط: الجدول متقاعد ويُجاب سحبه
    // بقائمة فارغة (`kRetiredSyncTables`).
    //
    // v201 §10 — 38 عموداً مضافاً إلى جداول مسحوبة. **ليس فيه** جداول 201
    // الجديدة (`delivery_notes`، `delivery_note_items`،
    // `user_branch_permissions`: عميل 200 لا يطلبها أصلاً) ولا
    // `user_branch_access.role_id` (لقطة خارج السحب العام). تحرس مطابقته
    // لـ`kV201AddedColumns` اختبارات `client_schema_*`.
    201: {
      'sales_invoices': {'source', 'sales_order_id', 'original_invoice_id'},
      'sales_orders': {
        'rep_employee_id',
        'payment_method',
        'currency_id',
        'exchange_rate',
        'price_list_id',
        'delivery_address',
        'delivery_terms',
        'customer_ref',
        'user_id',
        'branch_id',
        'prices_include_tax',
        'cancel_reason',
        'approved_at',
        'approved_by',
        'quotation_id',
        'cancelled_at',
        'cancelled_by',
      },
      'sales_order_items': {
        'unit_name',
        'quantity_in_base',
        'line_no',
        'invoiced_qty',
      },
      'quotations': {
        'currency_id',
        'exchange_rate',
        'branch_id',
        'prices_valid_until_expiry',
        'prices_include_tax',
        'rep_employee_id',
        'customer_ref',
        'cancel_reason',
        'followup_status',
        'cancelled_at',
        'cancelled_by',
      },
      'quotation_items': {'unit_name', 'quantity_in_base', 'converted_qty'},
    },
    // v202 (schema_202_design_v9 §3-أ) — 23 عموداً مضافاً إلى عشرة جداول قائمة.
    // **ليس فيه** جداول 202 الخمسة عشر الجديدة، ولا `journal_entries.created_by`
    // ولا `commercial_papers.drawer_name` (خامّان قائمان يعرفهما عميل 201).
    // `journal_entry_lines.branch_id` مدرج للاتساق (السطر يُحمل مع رأسه).
    // تحرس مطابقته لـ`kV202AddedColumns` `schema_v202_columns_guard_test`.
    202: {
      'attachments': {
        'version_no',
        'supersedes_global_id',
        'locked_at',
        'stage_key',
        'scan_status',
        'scanned_at',
        'deleted_by',
        'delete_reason',
      },
      'commercial_papers': {
        'current_location_id',
        'current_account_id',
        'location_since',
      },
      'users': {'refund_limit'},
      'journal_entries': {'voucher_number'},
      'stock_movements': {
        'effective_at',
        'source_line_global_id',
        'reverses_movement_global_id',
      },
      'manufacturing_orders': {'overhead_percent_applied'},
      'purchase_invoices': {'supplier_ref_override_reason'},
      'safes': {'settlement_account_id', 'click_posting_mode'},
      'products': {'unit_weight', 'unit_volume'},
      'journal_entry_lines': {'branch_id'},
    },
    // v203 — 24 عموداً على تسعة جداول Drift قائمة + أعمدة `modifier_items` الخام
    // الثلاثة (جدول مسحوب بـ`SELECT *` كغيره).
    // **ليس فيه** جداول 203 التسعة الجديدة: عميل 202 لا يطلبها. تحرس مطابقته
    // لـ`kV203AddedColumns` `schema_v203_columns_guard_test`.
    203: {
      'price_lists': {'channel', 'branch_id', 'priority'},
      'price_list_items': {'product_unit_id'},
      'offers': {'priority'},
      'sales_invoice_items': {
        'price_list_id',
        'offer_id',
        'config_json',
        'parent_line_global_id',
        'original_line_global_id',
      },
      'sales_invoices': {'service_amount'},
      'table_order_items': {
        'unit_name',
        'quantity_in_base',
        'config_json',
        'price_list_id',
        'offer_id',
      },
      'table_orders': {
        'session_no',
        'customer_id',
        'customer_name',
        'cancel_reason',
        'service_rate',
      },
      'table_order_payments': {'source_table_order_id'},
      'parties': {'email', 'customer_kind'},
      'modifier_items': {
        'max_quantity',
        'linked_product_id',
        'stock_quantity',
      },
    },
  };

  static int parse(String? header) =>
      int.tryParse((header ?? '').trim()) ?? legacySchema;

  /// المخطط الذي أعلنه العميل فعلاً، أو `null` إن غابت الترويسة أو لم تُقرأ
  /// (الهواتف لا ترسلها). بخلاف [parse] لا يُفترض شيء للغائب.
  static int? announced(String? header) => int.tryParse((header ?? '').trim());

  static bool isTooOld(int clientSchema) => clientSchema < minSupported;

  /// Columns of [table] the client (at [clientSchema]) does not have yet.
  static Set<String> columnsToStrip(String table, int clientSchema) => {
        for (final e in columnsAddedAt.entries)
          if (e.key > clientSchema) ...?e.value[table],
      };
}
