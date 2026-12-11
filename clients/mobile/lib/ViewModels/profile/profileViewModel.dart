import '../../utilities/app_errors.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/auth/authRepository.dart';
import '../../data/auth/googleSignIn.dart';

import '../../data/auth/authApiClient.dart';
import '../../utilities/passwordValidation.dart';

enum PasswordChangeResult { changed, signInRequired, failed }

class ProfileViewModel extends ChangeNotifier {
  ProfileViewModel(this._repository);

  final AuthRepository _repository;
  bool _disposed = false;
  AuthProfile? profile;
  String? profileMessage;
  Timer? _profileMessageTimer;
  bool profileBusy = false;

  Future<bool> loadProfile() => _runProfileAction(_repository.profile);

  void clearProfileMessage() {
    _profileMessageTimer?.cancel();
    _profileMessageTimer = null;
    if (profileMessage == null) return;
    profileMessage = null;
    notifyListeners();
  }

  Future<bool> saveProfile(String input, String? avatar) async {
    if (profileBusy || profile == null) return false;
    _profileMessageTimer?.cancel();
    final name = input.trim();
    if (name.isEmpty || name.runes.length > 100) {
      profileMessage = 'Escribe un nombre de 1 a 100 caracteres.';
      notifyListeners();
      return false;
    }
    if (name.runes.any((c) => c < 32 || (c >= 127 && c <= 159))) {
      profileMessage = 'El nombre contiene caracteres de control.';
      notifyListeners();
      return false;
    }
    return _runProfileAction(
      () => _repository.updateProfile(name, avatar),
      success: 'Perfil actualizado.',
    );
  }

  Future<bool> _runProfileAction(
    Future<AuthProfile> Function() action, {
    String? success,
  }) async {
    if (profileBusy) return false;
    _profileMessageTimer?.cancel();
    profileBusy = true;
    profileMessage = null;
    notifyListeners();
    try {
      final profile = await action();
      if (_disposed) return false;
      this.profile = profile;
      profileMessage = success;
      if (success != null) {
        _profileMessageTimer = Timer(
          const Duration(seconds: 4),
          clearProfileMessage,
        );
      }
      return true;
    } catch (failure, stack) {
      profileMessage = AppErrors.message(
        'profile.load-or-save',
        failure,
        stack,
        success == null
            ? 'No se pudo cargar el perfil.'
            : 'No se pudo guardar el perfil.',
      );
      return false;
    } finally {
      profileBusy = false;
      if (!_disposed) notifyListeners();
    }
  }

  bool isLoggingOut = false;
  String? logoutError;

  bool connectionsBusy = false;
  bool connectionsLoaded = false;
  bool needsPassword = false;
  ({String? email})? connection;
  String? connectionMessage;

  Future<void> loadConnections() => _connectionAction(() async {
    connection = await _repository.googleConnection();
    connectionsLoaded = true;
    needsPassword = false;
  });

  Future<void> linkGoogle({String? password}) => _connectionAction(() async {
    if (!connectionsLoaded || connection != null) return;
    if (needsPassword && (password == null || password.isEmpty)) {
      connectionMessage = 'Introduce tu contraseña de Sonimbus.';
      return;
    }
    await _repository.linkGoogle(password: needsPassword ? password : null);
    connection = (email: null);
    needsPassword = false;
    connectionMessage = 'Cuenta de Google vinculada.';
    connection = await _repository.googleConnection();
  });

  Future<void> _connectionAction(Future<void> Function() action) async {
    if (connectionsBusy || changingPassword || isLoggingOut) return;
    connectionsBusy = true;
    connectionMessage = null;
    notifyListeners();
    try {
      await action();
    } on GoogleSignInException catch (e, stack) {
      AppErrors.record('profile.google', e, stack);
      connectionMessage = e.message;
    } on LoginException catch (e) {
      if (e.problem == '/problems/reauthentication-required')
        needsPassword = true;
      connectionMessage = switch (e.problem) {
        '/problems/reauthentication-required' =>
          'Confirma tu contraseña de Sonimbus para continuar.',
        '/problems/invalid-credentials' ||
        '/problems/invalid-current-password' =>
          'La contraseña de Sonimbus es incorrecta.',
        '/problems/identity-already-linked' =>
          'Esa cuenta de Google ya está vinculada a otra cuenta de Sonimbus.',
        '/problems/provider-already-linked' =>
          'Esta cuenta ya tiene Google vinculado. Consulta tus conexiones.',
        '/problems/account-link-conflict' =>
          'La vinculación entra en conflicto con otra cuenta.',
        '/problems/invalid-access-token' =>
          'Tu sesión ha vencido. Vuelve a iniciar sesión.',
        '/problems/account-not-allowed' =>
          'Tu cuenta no está habilitada para vincular Google.',
        '/problems/invalid-google-credentials' =>
          'Auth no pudo confirmar tu identidad con Google. Inicia un nuevo intento.',
        _ when e.statusCode == 429 =>
          'Demasiados intentos. Inténtalo más tarde.',
        _ => 'No se pudo completar la solicitud. Consulta tus conexiones e inténtalo de nuevo.',
      };
    } catch (failure, stack) {
      connectionMessage = AppErrors.message(
        'profile.google',
        failure,
        stack,
        'No se pudo completar la vinculación con Google.',
      );
    } finally {
      connectionsBusy = false;
      if (!_disposed) notifyListeners();
    }
  }

  bool changingPassword = false;
  String? passwordError;

  Future<PasswordChangeResult> changePassword(
    String current,
    String replacement,
    String confirmation,
  ) async {
    if (changingPassword || isLoggingOut) return PasswordChangeResult.failed;
    if (current.trim().isEmpty) {
      passwordError = 'Escribe la contraseña actual.';
    } else if (replacement.trim().isEmpty) {
      passwordError = 'Escribe la nueva contraseña.';
    } else if (confirmation.trim().isEmpty) {
      passwordError = 'Confirma la nueva contraseña.';
    } else if (replacement != confirmation) {
      passwordError = 'Las contraseñas no coinciden.';
    } else if (current == replacement) {
      passwordError = 'Elige una contraseña diferente de la actual.';
    } else if (!isValidAuthPassword(replacement)) {
      passwordError =
          'La nueva contraseña debe cumplir los requisitos indicados.';
    } else {
      passwordError = null;
      changingPassword = true;
      notifyListeners();
      try {
        await _repository.changePassword(current, replacement);
        return PasswordChangeResult.changed;
      } on LoginException catch (e) {
        if (e.statusCode == 401) return PasswordChangeResult.signInRequired;
        passwordError = switch (e.problem) {
          '/problems/invalid-current-password' =>
            'La contraseña actual es incorrecta.',
          '/problems/invalid-password' =>
            'Revisa los requisitos de la nueva contraseña.',
          '/problems/password-unchanged' =>
            'Elige una contraseña diferente de la actual.',
          '/problems/password-change-not-allowed' =>
            'Esta cuenta no permite cambiar la contraseña.',
          '/problems/credentials-changed' =>
            'Las credenciales cambiaron. Vuelve a iniciar sesión.',
          _ when e.statusCode == 429 =>
            'Demasiados intentos. Inténtalo más tarde.',
          _ => 'No se pudo confirmar el cambio. Comprueba tu conexión e inténtalo de nuevo.',
        };
      } catch (failure, stack) {
        passwordError = AppErrors.message(
          'profile.password',
          failure,
          stack,
          'No se pudo completar el cambio de contraseña.',
        );
      } finally {
        changingPassword = false;
        if (!_disposed) notifyListeners();
      }
      return PasswordChangeResult.failed;
    }
    notifyListeners();
    return PasswordChangeResult.failed;
  }

  void clearLogoutError() {
    if (logoutError == null) return;
    logoutError = null;
    notifyListeners();
  }

  Future<bool> logout() async {
    if (isLoggingOut || changingPassword) return false;
    isLoggingOut = true;
    logoutError = null;
    notifyListeners();
    try {
      await _repository.logout();
      return true;
    } catch (failure, stack) {
      logoutError = AppErrors.message(
        'auth.logout',
        failure,
        stack,
        'No se pudo cerrar la sesión. Inténtalo de nuevo.',
      );
      return false;
    } finally {
      isLoggingOut = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _profileMessageTimer?.cancel();
    super.dispose();
  }
}
