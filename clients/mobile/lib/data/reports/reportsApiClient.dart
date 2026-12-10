import 'dart:typed_data';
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
    T Function(Map<String, dynamic>, ReportSnapshot?) parse,
  ) async {
    final session = await _auth.restoreSession();
    if (session == null) throw const ReportsHttpException(401);
    final uri = gateway.replace(
      pathSegments: ['api', 'v1', 'groups', groupId, 'reports', kind],
      queryParameters: {'start_date': _date(start), 'end_date': _date(end)},
    );
    final requestedAt = DateTime.now().toUtc();
    final response = await _http
        .get(
          uri,
          headers: {
            'Authorization': 'Bearer ${session.accessToken}',
            'Accept': 'application/json',
          },
        )
        .timeout(const Duration(seconds: 15));
    await _check(response, session.accessToken);
    final token = response.headers['x-report-snapshot'];
    final snapshot = token == null || token.isEmpty
        ? null
        : (
            groupId: groupId,
            kind: kind,
            token: token,
            expiresAt: requestedAt.add(const Duration(minutes: 15)),
          );
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (body is! Map<String, dynamic>)
      throw const FormatException('Reporte inválido');
    try {
      return parse(body, snapshot);
    } on TypeError {
      throw const FormatException('Datos del reporte inválidos');
    }
  }

  Future<Uint8List> export(
    ReportSnapshot copy,
    ReportExportFormat format,
  ) async {
    final session = await _auth.restoreSession();
    if (session == null) throw const ReportsHttpException(401);
    final uri = gateway.replace(
      pathSegments: [
        'api',
        'v1',
        'groups',
        copy.groupId,
        'reports',
        copy.kind,
        'export',
        format.name,
      ],
    );
    final response = await _http
        .post(
          uri,
          headers: {
            'Authorization': 'Bearer ${session.accessToken}',
            'X-Report-Snapshot': copy.token,
          },
        )
        .timeout(const Duration(seconds: 15));
    await _check(response, session.accessToken);
    return response.bodyBytes;
  }

  Future<void> _check(http.Response response, String token) async {
    if (response.statusCode == 401) await _auth.checkRejectedToken(token);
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
  }

  static String _date(DateTime date) => date.toIso8601String().split('T').first;
}
