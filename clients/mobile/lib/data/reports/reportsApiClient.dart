import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/authRepository.dart';
import 'reportModels.dart';

class ReportsHttpException implements Exception {
  const ReportsHttpException(this.statusCode, {this.problem});
  final int statusCode;
  final String? problem;
}

class ReportsApiClient {
  ReportsApiClient(this._http, this.gateway, this._auth);

  final http.Client _http;
  final Uri gateway;
  final AuthRepository _auth;

  Future<MessageReport> messages(
    String groupId,
    DateTime start,
    DateTime end,
  ) => _query(groupId, start, end, 'messages', MessageReport.fromJson);

  Future<ParticipationReport> participation(
    String groupId,
    DateTime start,
    DateTime end,
  ) => _query(
    groupId,
    start,
    end,
    'participation',
    ParticipationReport.fromJson,
  );

  Future<TaskStateReport> tasks(String groupId, DateTime start, DateTime end) =>
      _query(groupId, start, end, 'tasks', TaskStateReport.fromJson);

  Future<T> _query<T>(
    String groupId,
    DateTime start,
    DateTime end,
    String kind,
    T Function(Map<String, dynamic>) parse,
  ) async {
    final session = await _auth.restoreSession();
    if (session == null) throw const ReportsHttpException(401);
    final uri = gateway.replace(
      pathSegments: ['api', 'v1', 'groups', groupId, 'reports', kind],
      queryParameters: {'start_date': _date(start), 'end_date': _date(end)},
    );
    final response = await _http
        .get(
          uri,
          headers: {
            'Authorization': 'Bearer ${session.accessToken}',
            'Accept': 'application/json',
          },
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 401)
      await _auth.checkRejectedToken(session.accessToken);
    if (response.statusCode != 200) {
      String? problem;
      try {
        if (jsonDecode(utf8.decode(response.bodyBytes)) case {
          'type': String value,
        }) {
          problem = value;
        }
      } on FormatException {
        // A gateway error can have a plain-text body.
      }
      throw ReportsHttpException(response.statusCode, problem: problem);
    }
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (body is! Map<String, dynamic>)
      throw const FormatException('Reporte inválido');
    try {
      return parse(body);
    } on TypeError {
      throw const FormatException('Datos del reporte inválidos');
    }
  }

  static String _date(DateTime date) => date.toIso8601String().split('T').first;
}
