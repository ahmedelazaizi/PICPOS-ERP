/// Non-FFI platforms (web): there is no native keep-awake call.
typedef ExecutionStateSetter = int Function(int flags);

/// Returns `null` when no native setter is available on this platform.
ExecutionStateSetter? createNativeExecutionStateSetter() => null;
