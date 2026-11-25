import 'package:flutter/foundation.dart';

import '../../data/auth/auth-api-client.dart';
import '../../data/auth/auth-repository.dart';

class LoginViewModel extends ChangeNotifier {
  LoginViewModel(this._repository);

  final AuthRepository _repository;
  bool isLoading = false;
  String? errorMessage;
  bool _disposed = false;

  Future<bool> login(String email, String password) async {
    if (isLoading) return false;
    if (email.trim().isEmpty || password.isEmpty) {
      errorMessage = 'Todos los campos son obligatorios';
      notifyListeners();
      return false;
    }
    isLoading = true;
    errorMessage = null;
    notifyListeners();
    try {
      await _repository.login(email: email.trim(), password: password);
      return true;
    } on LoginException catch (error) {
      errorMessage = switch (error.reason) {
        LoginFailure.invalidCredentials => 'Correo o contraseña incorrectos',
        LoginFailure.connection => 'No se pudo conectar con Sonimbus',
        LoginFailure.server when error.statusCode == 429 =>
          'Demasiados intentos. Inténtalo más tarde.',
        _ => 'El servicio de acceso no está disponible',
      };
    } on Exception {
      errorMessage = 'No se pudo completar el inicio de sesión';
    } finally {
      isLoading = false;
      if (!_disposed) notifyListeners();
    }
    return false;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
