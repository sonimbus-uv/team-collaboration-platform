import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/auth/authApiClient.dart';
import 'package:mobile/data/auth/authRepository.dart';
import 'package:mobile/data/reports/reportModels.dart';
import 'package:mobile/data/reports/reportsApiClient.dart';

class TestAuth extends Fake implements AuthRepository {
  AuthSession? session = AuthSession(
    accessToken: 'current',
    refreshToken: 'refresh',
    accessExpiresIn: const Duration(seconds: 60),
    sessionExpiresAt: DateTime.utc(2030),
    sessionId: 'session',
    accountId: 'user',
  );
  String? rejected;
  @override
  Future<AuthSession?> restoreSession() async => session;
  @override
  Future<void> checkRejectedToken(String token) async {
    rejected = token;
  }
}

void main() {
  final start = DateTime(2026, 12, 8, 23, 59);
  final end = DateTime(2026, 12, 9);
  const group = '26dd67a5-535c-4af3-bd25-55f696d4e562';
  const common = {
    'start_date': '2026-12-08',
    'end_date': '2026-12-09',
    'time_zone': 'America/Mexico_City',
  };
  const instant = '2026-12-09T06:00:00Z';
  late TestAuth auth;
  setUp(() => auth = TestAuth());
  ReportsApiClient client(
    String kind,
    Map<String, Object?> fields, {
    int status = 200,
  }) => ReportsApiClient(
    MockClient((request) async {
      expect(request.method, 'GET');
      expect(
        request.url,
        Uri.parse(
          'https://localhost:8443/api/v1/groups/$group/reports/$kind?start_date=2026-12-08&end_date=2026-12-09',
        ),
      );
      expect(request.headers['Authorization'], 'Bearer current');
      return http.Response(jsonEncode({...common, ...fields}), status);
    }),
    Uri.parse('https://localhost:8443'),
    auth,
  );
  test(
    'messages preserve calendar dates, coverage and nullable counts',
    () async {
      final r = await client('messages', {
        'collection_started_at': instant,
        'days': [
          {'date': '2026-12-08', 'coverage': 'none', 'count': null},
          {'date': '2026-12-09', 'coverage': 'partial', 'count': 0},
        ],
        'total': 0,
      }).messages(group, start, end);
      expect([r.startDate, r.endDate, r.timeZone], common.values.toList());
      expect(r.collectionStartedAt, DateTime.parse(instant));
      expect(r.days.first, (
        date: '2026-12-08',
        coverage: ReportCoverage.none,
        count: null,
      ));
      expect(r.days.last, (
        date: '2026-12-09',
        coverage: ReportCoverage.partial,
        count: 0,
      ));
      expect(r.total, 0);
    },
  );
  test('participation maps members, totals and observation window', () async {
    const counts = {
      'messages': 2,
      'tasks_created': 3,
      'task_status_changes': 1,
    };
    final r = await client('participation', {
      'coverage': 'full',
      'observed_from': instant,
      'observed_until': '2026-12-10T06:00:00Z',
      'members': [
        {'user_id': group, ...counts},
      ],
      'unattributed_messages': 1,
      'totals': {...counts, 'messages': 3},
    }).participation(group, start, end);
    expect(r.coverage, ReportCoverage.full);
    expect(r.observedFrom, DateTime.parse(instant));
    expect(r.observedUntil, DateTime.utc(2026, 12, 10, 6));
    expect(r.members.single, (
      userId: group,
      counts: (messages: 2, tasksCreated: 3, taskStatusChanges: 1),
    ));
    expect(r.unattributedMessages, 1);
    expect(r.totals, (messages: 3, tasksCreated: 3, taskStatusChanges: 1));
  });
  test('tasks map all three statuses and the cutoff', () async {
    final r = await client('tasks', {
      'coverage': 'partial',
      'observed_until': instant,
      'statuses': {'pending': 0, 'in_progress': 1, 'done': 2},
      'total': 3,
    }).tasks(group, start, end);
    expect(r.statuses, (pending: 0, inProgress: 1, done: 2));
    expect(r.total, 3);
    expect(r.observedUntil, DateTime.parse(instant));
    expect(r.coverage, ReportCoverage.partial);
  });
  test('no coverage retains nulls in all reports', () async {
    final messages = await client('messages', {
      'collection_started_at': null,
      'days': [
        {'date': '2026-12-08', 'coverage': 'none', 'count': null},
      ],
      'total': null,
    }).messages(group, start, end);
    expect(messages.collectionStartedAt, isNull);
    expect(messages.total, isNull);
    final p = await client('participation', {
      'coverage': 'none',
      'observed_from': null,
      'observed_until': null,
      'members': [],
      'totals': null,
      'unattributed_messages': null,
    }).participation(group, start, end);
    expect([
      p.observedFrom,
      p.observedUntil,
      p.totals,
      p.unattributedMessages,
    ], everyElement(isNull));
    final t = await client('tasks', {
      'coverage': 'none',
      'observed_until': null,
      'statuses': null,
      'total': null,
    }).tasks(group, start, end);
    expect([t.observedUntil, t.statuses, t.total], everyElement(isNull));
  });
  for (final status in [400, 401, 403, 503]) {
    test('preserves HTTP $status and checks only rejected sessions', () async {
      await expectLater(
        client('tasks', {
          'type': '/problems/test',
        }, status: status).tasks(group, start, end),
        throwsA(
          isA<ReportsHttpException>()
              .having((e) => e.statusCode, 'status', status)
              .having((e) => e.problem, 'problem', '/problems/test'),
        ),
      );
      expect(auth.rejected, status == 401 ? 'current' : null);
    });
  }
  test('missing session does not send a request', () async {
    auth.session = null;
    final api = ReportsApiClient(
      MockClient((_) async => fail('Unexpected HTTP request')),
      Uri.https('localhost'),
      auth,
    );
    await expectLater(
      api.messages(group, start, end),
      throwsA(isA<ReportsHttpException>()),
    );
  });
  test('missing required nullable fields are invalid', () async {
    await expectLater(
      client('tasks', {
        'coverage': 'none',
        'total': null,
        'statuses': null,
      }).tasks(group, start, end),
      throwsFormatException,
    );
  });
}
