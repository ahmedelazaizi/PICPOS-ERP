import 'dart:ffi';
import 'dart:io' show Platform;

/// Signature of the native `SetThreadExecutionState` wrapper: takes the
/// EXECUTION_STATE flags, returns the previous state (0 on failure).
typedef ExecutionStateSetter = int Function(int flags);

typedef _SetThreadExecutionStateC = Uint32 Function(Uint32 flags);
typedef _SetThreadExecutionStateDart = int Function(int flags);

/// Binds `kernel32!SetThreadExecutionState` on Windows; `null` elsewhere or
/// when the symbol cannot be resolved.
ExecutionStateSetter? createNativeExecutionStateSetter() {
  if (!Platform.isWindows) return null;
  // Never touch the real OS power state from `flutter test` runs.
  if (Platform.environment.containsKey('FLUTTER_TEST')) return null;
  try {
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    final fn = kernel32.lookupFunction<_SetThreadExecutionStateC,
        _SetThreadExecutionStateDart>('SetThreadExecutionState');
    return (flags) => fn(flags);
  } catch (_) {
    return null;
  }
}
