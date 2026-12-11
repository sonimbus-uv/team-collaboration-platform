import '../../utilities/app_errors.dart';
import '../../utilities/emailValidation.dart';

import 'package:flutter/foundation.dart';

import '../../data/auth/authApiClient.dart';
import '../../data/auth/authRepository.dart';
import '../../data/auth/googleSignIn.dart';
import '../../data/auth/registrationAttempt.dart';

class LoginViewModel extends ChangeNotifier {
  LoginViewModel(this._repository);

  final AuthRepository _repository;
  bool isLoading = false;
  String? errorMessage;
  bool canVerifyAccount = false;
  bool _disposed = false;

  Future<bool> login(String email, String password) async {
    if (isLoading) return false;
    final address = email.trim();
    final validation =
        emailError(address) ??
        (password.trim().isEmpty ? 'Escribe tu contraseña.' : null);
    if (validation != null) {
      errorMessage = validation;
      notifyListeners();
      return false;
    }
    return _submit(
      () => _repository.login(email: email.trim(), password: password),
    );
  }

  Future<bool> loginWithGoogle() =>
      _submit(_repository.loginWithGoogle, google: true);

  Future<bool> _submit(
    Future<AuthSession> Function() submit, {
    bool google = false,
  }) async {
    if (isLoading) return false;
    isLoading = true;
    errorMessage = null;
    canVerifyAccount = false;
    notifyListeners();
    try {
      await submit();
      return true;
    } on LoginException catch (error) {
      canVerifyAccount =
          !google && error.reason == LoginFailure.invalidCredentials;
      errorMessage = error.unavailable
          ? 'El servicio de acceso no está disponible. Comprueba tu conexión e inténtalo de nuevo.'
          : google
          ? googleSignInError(error)
          : switch (error.reason) {
              LoginFailure.invalidCredentials =>
                'Correo o contraseña incorrectos',
              LoginFailure.connection => 'No se pudo conectar con Sonimbus',
              LoginFailure.server when error.statusCode == 429 =>
                'Demasiados intentos. Inténtalo más tarde.',
              _ => 'El servicio de acceso no está disponible',
            };
    } on GoogleSignInException catch (error, stack) {
      AppErrors.record('auth.google', error, stack);
      errorMessage = googleSignInError(error);
    } catch (error, stack) {
      errorMessage = AppErrors.message(
        'auth.login',
        error,
        stack,
        'No se pudo completar el inicio de sesión.',
      );
    } finally {
      isLoading = false;
      if (!_disposed) notifyListeners();
    }
    return false;
  }

  Future<RegistrationAttempt?> pendingVerification(String email) =>
      _repository.pendingVerification(email);

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
