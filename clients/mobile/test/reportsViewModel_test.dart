import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/ViewModels/reports/reportsViewModel.dart';

void main() {
  test(
    'queries the active group and clears the result when filters change',
    () async {
      final model = ReportsViewModel('group', (id) async => id == 'group');
      addTearDown(model.dispose);
      await model.query();
      expect(model.hasData, isTrue);
      model.selectType(ReportsViewModel.types.last);
      expect(model.hasData, isFalse);
      await model.query();
      model.selectDate(DateTime(2026, 12, 1), isStart: true);
      expect(model.startDate, DateTime(2026, 12, 1));
      expect(model.hasData, isFalse);
    },
  );

  test('invalidated and disposed queries cannot restore results', () async {
    final reply = Completer<bool>();
    final model = ReportsViewModel('group', (_) => reply.future);
    final first = model.query();
    model.selectType(ReportsViewModel.types.first);
    final second = model.query();
    model.dispose();
    reply.complete(true);
    await Future.wait([first, second]);
    expect(model.hasData, isFalse);
  });

  test('denial and connection failure hide the result', () async {
    var calls = 0;
    final model = ReportsViewModel('group', (_) async {
      if (++calls == 1) return false;
      throw StateError('offline');
    });
    addTearDown(model.dispose);
    await model.query();
    expect(model.hasData, isFalse);
    expect(model.error, isNull);
    await model.query();
    expect(model.error, isNotNull);
    expect(model.checkingAccess, isFalse);
  });
}
