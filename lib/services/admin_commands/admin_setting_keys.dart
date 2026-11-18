/// Setting keys that guard remote admin commands. Kept in a file of their own
/// (no imports) so the sync layer can name them without depending on the
/// executor; they are host-local and never synced or written through the API
/// (review I3).
library;

/// The owner's kill switch for every remote admin command.
const String kAdminRemoteCommandsSettingKey = 'admin_remote_commands_enabled';

/// Prefix of the per-user mobile-admin password verifiers.
const String kMobileAdminUserSettingPrefix = 'mobile_admin_user_';
