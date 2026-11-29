import 'package:flutter/foundation.dart';

import '../../utilities/codeValidation.dart';
import '../../data/auth/auth-api-client.dart';
import '../../data/auth/auth-repository.dart';
import '../../utilities/emailValidation.dart';
import '../../utilities/passwordValidation.dart';

class RecoverPasswordViewModel extends ChangeNotifier {
  RecoverPasswordViewModel(this._repository);
  final AuthRepository _repository;
  String? _attempt;
  String _email = '';
  bool get awaitingCode => _attempt != null;
  bool busy = false;
  String? error;
  String? info;
  bool _disposed = false;

  Future<bool> requestCode(String input) async {
    if (busy) return false;
    final email = input.trim();
    if (!isValidEmailFormat(email)) {
      return _invalid('Introduce un correo electrónico válido.');
    }
    return _run(() async {
      _attempt = await _repository.requestRecovery(email);
      _email = email;
      info = 'Si el correo está registrado, recibirás un código para restablecer tu contraseña.';
    });
  }

  Future<bool> resend() => requestCode(_email);

  Future<bool> reset(String code, String password, String confirmation) async {
    final attempt = _attempt;
    if (busy || attempt == null) return false;
    code = code.trim();
    if (!isValidAuthCode(code))
      return _invalid('Introduce el código de 8 dígitos.');
    if (password != confirmation)
      return _invalid('Las contraseñas no coinciden.');
    if (!isValidAuthPassword(password))
      return _invalid('La contraseña debe cumplir los requisitos indicados.');
    return _run(() async {
      await _repository.resetPassword(attempt, code, password);
      _attempt = null;
    });
  }

  bool _invalid(String message) {
    error = message;
    info = null;
    notifyListeners();
    return false;
  }

  Future<bool> _run(Future<void> Function() operation) async {
    busy = true;
    error = null;
    info = null;
    notifyListeners();
    try {
      await operation();
      return true;
    } on LoginException catch (e) {
      error = switch (e.problem) {
        '/problems/invalid-recovery-code' =>
          'El código es incorrecto o ha caducado.',
        '/problems/invalid-password' =>
          'Revisa los requisitos de la contraseña.',
        '/problems/password-unchanged' =>
          'Elige una contraseña diferente de la actual.',
        '/problems/credentials-changed' =>
          'Las credenciales cambiaron. Solicita otro código.',
        _ when e.statusCode == 429 =>
          'Demasiados intentos. Inténtalo más tarde.',
        _ when e.reason == LoginFailure.connection =>
          'No se pudo conectar con Sonimbus.',
        _ => 'No se pudo completar la recuperación. Inténtalo de nuevo.',
      };
      return false;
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
