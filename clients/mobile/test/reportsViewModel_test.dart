import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/ViewModels/reports/reportsViewModel.dart';
import 'package:mobile/data/reports/reportModels.dart';
import 'package:mobile/data/reports/reportsApiClient.dart';
import 'package:mobile/data/reports/reportsRepository.dart';

class TestReports extends Fake implements ReportsRepository {
  final calls = <(ReportType, String, DateTime, DateTime)>[];
  final replies = <Completer<GroupReport>>[];
  @override
  Future<GroupReport> query(
    ReportType type,
    String group,
    DateTime start,
    DateTime end,
  ) {
    calls.add((type, group, start, end));
    replies.add(Completer<GroupReport>());
    return replies.last.future;
  }
}

void main() {
  final report = MessageReport.fromJson({
    'start_date': '2026-12-01',
    'end_date': '2026-12-02',
    'time_zone': 'America/Mexico_City',
    'days': <Map<String, dynamic>>[],
    'total': null,
    'collection_started_at': null,
  });
  for (final (offset, allowed) in [
    (0, true),
    (30, true),
    (31, false),
    (-1, false),
  ]) {
    test('inclusive calendar period with end offset $offset', () async {
      final repo = TestReports();
      var accessChecks = 0;
      final model = ReportsViewModel('g', (_) async {
        accessChecks++;
        return true;
      }, repo);
      addTearDown(model.dispose);
      // Cross a month boundary and leap day. Clock times must not shorten the period.
      model.selectDate(DateTime(2024, 2, 20, 23, 55), isStart: true);
      model.selectDate(DateTime(2024, 2, 20 + offset), isStart: false);
      expect(model.canQuery, allowed);
      expect(model.periodError == null, allowed);
      final query = model.query();
      await Future<void>.delayed(Duration.zero);
      expect(accessChecks, allowed ? 1 : 0);
      expect(repo.calls.length, allowed ? 1 : 0);
      if (allowed) repo.replies.single.complete(report);
      await query;
      if (!allowed) {
        model.selectDate(model.startDate, isStart: false);
        expect(model.canQuery, isTrue);
        expect(model.periodError, isNull);
      }
    });
  }
  test('only the latest query can publish a result or error', () async {
    final repo = TestReports();
    final model = ReportsViewModel('g', (_) async => true, repo);
    addTearDown(model.dispose);
    expect(model.result, isNull);
    final old = model.query();
    await model.query();
    await Future<void>.delayed(Duration.zero);
    expect(repo.calls.length, 1);
    model.selectType(ReportType.messages);
    final start = DateTime(2026, 12, 1), end = DateTime(2026, 12, 2);
    model.selectDate(start, isStart: true);
    model.selectDate(end, isStart: false);
    final current = model.query();
    expect(model.loading, isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(repo.calls.last, (ReportType.messages, 'g', start, end));
    repo.replies.last.complete(report);
    await current;
    repo.replies.first.completeError(const ReportsHttpException(503));
    await old;
    expect(model.result, same(report));
    expect(model.loading, isFalse);
    expect(model.error, isNull);
    model.selectDate(DateTime(2026, 12, 3), isStart: false);
    expect(model.result, isNull);
  });
  for (final failure in [
    const ReportsHttpException(503),
    TimeoutException('offline'),
  ]) {
    test('retries the same filters after ${failure.runtimeType}', () async {
      final repo = TestReports();
      final model = ReportsViewModel('g', (_) async => true, repo);
      addTearDown(model.dispose);
      final first = model.query();
      await Future<void>.delayed(Duration.zero);
      repo.replies.single.completeError(failure);
      await first;
      expect(model.canRetry, isTrue);
      expect(model.result, isNull);
      final retry = model.query();
      expect(model.canRetry, isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(repo.calls.last, repo.calls.first);
      repo.replies.last.complete(report);
      await retry;
      expect(model.error, isNull);
      expect(model.result, same(report));
    });
  }
  test('a denied group never reaches Reports', () async {
    final repo = TestReports();
    final model = ReportsViewModel('g', (_) async => false, repo);
    addTearDown(model.dispose);
    await model.query();
    expect(model.error, isNotNull);
    expect(repo.calls, isEmpty);
  });
  test(
    'retry clears the error and disposal ignores a pending result',
    () async {
      final repo = TestReports();
      final model = ReportsViewModel('g', (_) async => true, repo);
      final first = model.query();
      await Future<void>.delayed(Duration.zero);
      repo.replies.single.completeError(const ReportsHttpException(403));
      await first;
      expect(model.error, contains('rol'));
      expect(model.canRetry, isFalse);
      final retry = model.query();
      expect(model.error, isNull);
      await Future<void>.delayed(Duration.zero);
      model.dispose();
      repo.replies.last.complete(report);
      await retry;
      expect(model.result, isNull);
    },
  );
}
