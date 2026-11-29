import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';

import 'auth-api-client.dart';

typedef GoogleBrowser = Future<String> Function(Uri url);

Future<String> openGoogleBrowser(Uri url) => FlutterWebAuth2.authenticate(
  url: url.toString(),
  callbackUrlScheme: 'sonimbus',
);

class GoogleSignInException implements Exception {
  const GoogleSignInException(this.message);
  final String message;
}

class GoogleSignInFlow {
  GoogleSignInFlow(this._api, this._browser);
  final AuthApiClient _api;
  final GoogleBrowser _browser;

  Future<AuthSession> signIn() async {
    final proof = await _authorize();
    return _api.exchangeGoogleSignIn(
      proof.id,
      proof.secret,
      proof.code,
      proof.verifier,
    );
  }

  Future<void> link(String token) async {
    final proof = await _authorize(linkAccessToken: token);
    await _api.exchangeGoogleLink(
      proof.id,
      proof.secret,
      proof.code,
      proof.verifier,
    );
  }

  Future<({String id, String secret, String code, String verifier})>
  _authorize({String? linkAccessToken}) async {
    final random = Random.secure();
    final verifier = base64Url
        .encode(List.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
    final challenge = base64Url
        .encode(sha256.convert(ascii.encode(verifier)).bytes)
        .replaceAll('=', '');
    final attempt = await _api.startGoogleSignIn(
      challenge,
      linkAccessToken: linkAccessToken,
    );
    final String result;
    try {
      result = await _browser(attempt.url);
    } on PlatformException catch (e) {
      throw GoogleSignInException(
        e.code.toUpperCase() == 'CANCELED'
            ? 'Cancelaste el acceso con Google.'
            : 'No se pudo abrir o completar el acceso en el navegador.',
      );
    }
    final uri = Uri.tryParse(result);
    if (uri == null ||
        uri.scheme != 'sonimbus' ||
        uri.authority != 'auth' ||
        uri.path != '/google' ||
        uri.hasFragment) {
      throw const GoogleSignInException(
        'Respuesta de Google no válida. Inicia otro intento.',
      );
    }
    final params = uri.queryParametersAll;
    if (params.values.any((values) => values.length != 1) ||
        params['attempt_id']?.single != attempt.id) {
      throw const GoogleSignInException(
        'El retorno no corresponde al intento actual.',
      );
    }
    final error = params['error']?.single;
    if (error != null)
      throw GoogleSignInException(
        error == 'cancelled'
            ? 'Cancelaste el acceso con Google.'
            : 'Auth no pudo confirmar tu identidad con Google.',
      );
    final code = params['completion_code']?.single;
    if (code == null || code.isEmpty)
      throw const GoogleSignInException(
        'Falta el código de acceso. Inicia otro intento.',
      );
    return (
      id: attempt.id,
      secret: attempt.secret,
      code: code,
      verifier: verifier,
    );
  }
}

String googleSignInError(Exception error) {
  if (error is GoogleSignInException) return error.message;
  if (error is LoginException) {
    if (error.problem == '/problems/account-link-required')
      return 'Este correo ya pertenece a una cuenta Sonimbus. Inicia sesión con tu método habitual.';
    if (error.statusCode == 429)
      return 'Demasiados intentos. Inténtalo más tarde.';
    if (error.reason == LoginFailure.connection)
      return 'No se pudo conectar con Sonimbus.';
  }
  return 'No se pudo iniciar sesión con Google. Inicia un nuevo intento.';
}
