import '../../utilities/app_errors.dart';

import 'dart:convert';

import 'package:http/http.dart' as http;

class GroupFailure implements Exception {
  const GroupFailure(this.message, {this.retryable = false});
  final String message;
  final bool retryable;
}

class OpenProjectTasks extends GroupFailure {
  const OpenProjectTasks(this.count)
    : super('El proyecto tiene tareas pendientes.');
  final int? count;
}

class GroupApiClient {
  GroupApiClient(this._http, this.core, {this.onUnauthorized});
  final Future<void> Function(String token)? onUnauthorized;
  final http.Client _http;
  final Uri core;
  Future<http.Response> request(
    String method,
    String path, {
    required String token,
    Map<String, Object?>? data,
    Set<int>? accepted,
  }) async {
    final request = http.Request(method, core.resolve('/api/v1/$path'));
    request.headers['Authorization'] = 'Bearer $token';
    if (data != null) {
      request.headers['Content-Type'] = 'application/json';
      request.bodyBytes = utf8.encode(jsonEncode(data));
    }
    final response = await _http
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) await onUnauthorized?.call(token);
    if (!(accepted ?? {method == 'DELETE' ? 204 : 200}).contains(
      response.statusCode,
    )) {
      if (response.statusCode >= 500) {
        final reference = AppErrors.record(
          'core.http',
          GroupFailure('HTTP ${response.statusCode}'),
          StackTrace.current,
        );
        throw GroupFailure(
          'El servicio de grupos y canales no está disponible. Inténtalo de nuevo. Ref. $reference',
          retryable: true,
        );
      }
      if (method == 'POST' && path == 'groups' && response.statusCode == 422) {
        throw GroupFailure('Revisa el nombre y la descripción del grupo.');
      }
      if (response.headers['content-type']?.contains('json') == true) {
        Map<String, dynamic> problem = {};
        try {
          if (jsonDecode(utf8.decode(response.bodyBytes))
              case final Map<String, dynamic> body) {
            problem = body;
          }
        } on FormatException catch (failure, stack) {
          AppErrors.record('core.error-response', failure, stack);
        }
        final errors = problem['errors'];
        if (response.statusCode == 422 && errors is Map) {
          for (final (key, label) in [
            ('target_date', 'fecha objetivo'),
            ('due_date', 'fecha de vencimiento'),
          ]) {
            if (errors[key] case final List messages
                when messages.contains('must be today or later')) {
              throw GroupFailure('La $label debe ser de hoy o posterior.');
            }
          }
        }
        if (problem['type'] == '/problems/open-tasks') {
          final counts = errors is Map ? errors['open_tasks'] : null;
          throw OpenProjectTasks(
            counts is List && counts.isNotEmpty
                ? int.tryParse(counts.first.toString())
                : null,
          );
        }
        final message = switch (problem['type']) {
          '/problems/profile-managed-by-auth' =>
            'Tu nombre se administra en los datos de perfil de Auth.',
          '/problems/version-conflict' => 'Otra cuenta modificó la tarea. Recarga la versión actual antes de volver a editar.',
          '/problems/project-archived' =>
            'Este proyecto está finalizado y sus tareas son de solo lectura.',
          '/problems/last-admin' => 'El grupo debe conservar al menos un administrador. Designa a otro administrador en Miembros antes de abandonar el grupo.',
          '/problems/invitation-invalid' =>
            'El código no existe, caducó, fue revocado o ya agotó sus usos.',
          '/problems/conflict' when path.contains('/channels') =>
            'Ya existe un canal con ese nombre.',
          '/problems/conflict' when path.contains('projects') =>
            'Ya existe un proyecto activo con ese nombre. Elige otro nombre.',
          '/problems/banned' => 'Tu cuenta está bloqueada en este grupo.',
          _ => null,
        };
        if (message != null) throw GroupFailure(message);
      }
      throw GroupFailure(switch (response.statusCode) {
        401 => 'Tu sesión terminó.',
        403 => 'Tu rol no permite esta acción.',
        404 => 'El recurso ya no está disponible.',
        409 => 'El grupo está archivado.',
        422 => 'Revisa los datos de la solicitud.',
        429 => 'Demasiados intentos. Espera un momento antes de reintentar.',
        _ => 'No se pudo completar la solicitud en Sonimbus.',
      });
    }
    return response;
  }
}
