/// Set once, by the system administrator, when real work begins. From then on
/// the maintenance tool refuses every operation that erases documents. Nothing
/// in the application or the tool clears it.
const String kProductionStartedAtSettingKey = 'production_started_at';

/// JSON list of what the maintenance tool did, oldest first. Only ever added
/// to: no operation deletes or shortens it.
const String kMaintenanceLogSettingKey = 'maintenance_log';
