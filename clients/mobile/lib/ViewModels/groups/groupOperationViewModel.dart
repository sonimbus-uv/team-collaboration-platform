import 'package:flutter/foundation.dart';

import '../../data/groups/groupApiClient.dart';

abstract class GroupOperationViewModel extends ChangeNotifier {
  bool busy = false;
  String? error;
  bool _disposed = false;

  void changed() {
    if (!_disposed) notifyListeners();
  }

  @protected
  Future<bool> run(Future<void> Function() action, String fallback) async {
    if (busy || _disposed) return false;
    busy = true;
    error = null;
    changed();
    try {
      await action();
      return true;
    } catch (e) {
      error = e is GroupFailure ? e.message : fallback;
      return false;
    } finally {
      busy = false;
      changed();
    }
  }

  void clearError() {
    error = null;
    changed();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
