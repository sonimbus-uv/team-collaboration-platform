import '../../utilities/app_errors.dart';

import 'package:flutter/foundation.dart';

import '../../data/auth/authApiClient.dart';

abstract class RegistrationActionViewModel extends ChangeNotifier {
  bool busy = false;
  String? error;
  bool _disposed = false;

  Future<T?> run<T>(Future<T> Function() action, String invalidInput) async {
    if (busy) return null;
    busy = true;
    error = null;
    notifyListeners();
    try {
      return await action();
    } on LoginException catch (e) {
      error = switch (e.statusCode) {
        400 => invalidInput,
        409 => 'Este correo ya está registrado.',
        429 => 'Demasiados intentos. Inténtalo más tarde.',
        _ when e.reason == LoginFailure.connection =>
          'No se pudo conectar con Sonimbus.',
        _ => 'No se pudo completar la solicitud. Inténtalo de nuevo.',
      };
      return null;
    } catch (failure, stack) {
      error = AppErrors.message(
        'auth.registration',
        failure,
        stack,
        'No se pudo completar la solicitud.',
      );
      return null;
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
