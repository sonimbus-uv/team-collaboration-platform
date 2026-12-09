import 'dart:convert';

import 'package:http/http.dart' as http;

class GroupFailure implements Exception {
  const GroupFailure(this.message);
  final String message;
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
      if (method == 'POST' && path == 'groups' && response.statusCode != 401) {
        throw GroupFailure(
          response.statusCode == 422
              ? 'Revisa el nombre y la descripción.'
              : 'Core respondió HTTP ${response.statusCode} al crear el grupo.',
        );
      }
      if (response.headers['content-type']?.contains('json') == true) {
        final problem = jsonDecode(utf8.decode(response.bodyBytes));
        if (problem['type'] == '/problems/open-tasks') {
          final counts = problem['errors']?['open_tasks'];
          throw OpenProjectTasks(
            counts is List && counts.isNotEmpty
                ? int.tryParse(counts.first.toString())
                : null,
          );
        }
        final message = switch (problem['type']) {
          '/problems/profile-managed-by-auth' => 'Tu nombre se administra en los datos de perfil de Auth.',
          '/problems/version-conflict' => 'Otra cuenta modificó la tarea. Recarga la versión actual antes de volver a editar.',
          '/problems/project-archived' => 'Este proyecto está archivado.',
          '/problems/last-admin' =>
            'El grupo debe conservar al menos un administrador.',
          '/problems/invitation-invalid' =>
            'El código no existe, caducó, fue revocado o ya agotó sus usos.',
          '/problems/conflict' when path.contains('/channels') =>
            'Ya existe un canal con ese nombre.',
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
        _ => 'Core respondió HTTP ${response.statusCode}.',
      });
    }
    return response;
  }
}
