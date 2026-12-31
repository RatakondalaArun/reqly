import '../model/execution.dart';
import 'resolved_request.dart';

/// Lets a caller stop an in-flight send.
class CancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final l in List.of(_listeners)) {
      l();
    }
    _listeners.clear();
  }

  /// Registers [listener]; runs it at once if already cancelled.
  void onCancel(void Function() listener) {
    if (_cancelled) {
      listener();
    } else {
      _listeners.add(listener);
    }
  }

  void removeListener(void Function() listener) => _listeners.remove(listener);
}

/// Sends a [ResolvedRequest]. Never throws: every failure is an
/// [ExecutionFailure].
abstract interface class RequestExecutor {
  Future<ExecutionOutcome> execute(ResolvedRequest request, {CancelToken? cancel});

  /// Releases pooled connections.
  void close();
}
