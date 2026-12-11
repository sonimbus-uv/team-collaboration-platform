import '../../utilities/app_errors.dart';

import 'package:flutter/foundation.dart';

import '../../data/auth/authApiClient.dart';
import '../../data/auth/authRepository.dart';
import '../../utilities/emailValidation.dart';
import '../../utilities/codeValidation.dart';

class ContactEmailViewModel extends ChangeNotifier {
  ContactEmailViewModel(this._repository);
  final AuthRepository _repository;
  ContactEmail? contact;
  String? _attempt;
  bool get hasAttempt => _attempt != null;
  bool busy = false;
  bool _disposed = false;
  String? message;

  Future<void> load() => _run(() async {
    contact = await _repository.contactEmail();
    _attempt = null;
  });

  Future<void> request(String input) => _run(() async {
    final address = input.trim().toLowerCase();
    if (contact == null || contact!.verified) return;
    if (emailError(address) case final validation?) {
      message = validation;
      return;
    }
    final attempt = await _repository.requestContactCode(address);
    _attempt = attempt;
    if (attempt == null) {
      contact = await _repository.contactEmail();
      return;
    }
    contact = (email: null, verified: false, pending: address);
    message = 'Revisa tu correo para obtener el código de verificación.';
  });

  Future<void> resend() => _run(() async {
    final id = _attempt;
    if (id == null) return;
    _attempt = await _repository.resendContactCode(id);
    message = 'Reenvío solicitado. Usa el código más reciente.';
  });

  Future<void> verify(String input) => _run(() async {
    final id = _attempt;
    if (id == null) return;
    final code = input.trim();
    if (!isValidAuthCode(code)) {
      message = 'Introduce el código de ocho dígitos.';
      return;
    }
    await _repository.verifyContact(id, code);
    contact = (email: contact!.pending, verified: true, pending: null);
    _attempt = null;
    message = 'Correo de contacto verificado.';
  });

  void editAddress() {
    if (busy) return;
    _attempt = null;
    message = null;
    notifyListeners();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy) return;
    busy = true;
    message = null;
    notifyListeners();
    try {
      await action();
    } on LoginException catch (e) {
      message = switch (e.problem) {
        '/problems/invalid-verification-code' =>
          'El código es incorrecto o ha caducado.',
        '/problems/contact-email-in-use' =>
          'Ese correo ya se utiliza en otra cuenta.',
        '/problems/contact-email-change-not-supported' =>
          'Ya tienes un contacto verificado. Vuelve a consultar el perfil.',
        _ when e.statusCode == 401 =>
          'Vuelve a iniciar sesión para consultar tu correo.',
        _ when e.statusCode == 429 =>
          'Demasiados intentos. Inténtalo más tarde.',
        _ when e.statusCode == 400 => 'Revisa los datos e inténtalo de nuevo.',
        _ => 'No se pudo completar la solicitud. Inténtalo de nuevo.',
      };
    } catch (failure, stack) {
      message = AppErrors.message(
        'profile.contact-email',
        failure,
        stack,
        'No se pudo completar la verificación del correo.',
      );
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
