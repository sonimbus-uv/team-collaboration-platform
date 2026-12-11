import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/utilities/app_errors.dart';
import 'package:mobile/utilities/emailValidation.dart';
import 'package:mobile/utilities/input_validation.dart';
import 'package:mobile/utilities/json_payload.dart';

void main() {
  test(
    'persists a reference and stack without writing the exception payload',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'sonimbus-diagnostics-',
      );
      final logger = AppErrors(() async => dir);
      AppErrors.current = logger;
      addTearDown(() async {
        AppErrors.current = null;
        await logger.flushed;
        await dir.delete(recursive: true);
      });
      final message = AppErrors.message(
        'auth.test',
        const FormatException('secret-token', 'private-email@example.org'),
        StackTrace.current,
        'No se pudo consultar la cuenta.',
      );
      await logger.flushed;
      final raw = await File('${dir.path}/${AppErrors.logName}').readAsString();
      final entry = jsonDecode(raw) as Map<String, dynamic>;
      expect(entry['operation'], 'auth.test');
      expect(entry['type'], 'FormatException');
      expect(entry['stack'], isNotEmpty);
      expect(message, contains(entry['reference'] as String));
      for (final secret in ['secret-token', 'private-email@example.org']) {
        expect(raw, isNot(contains(secret)));
        expect(message, isNot(contains(secret)));
      }
    },
  );

  test('a storage failure leaves the diagnostic queue usable', () async {
    var attempts = 0;
    final logger = AppErrors(() async {
      attempts++;
      throw const FileSystemException('Cannot write');
    });
    AppErrors.current = logger;
    addTearDown(() => AppErrors.current = null);
    for (var i = 0; i < 2; i++) {
      final message = AppErrors.message(
        'files.test',
        TimeoutException('secret'),
        StackTrace.current,
        'No se pudo cargar el archivo.',
      );
      expect(message, contains('tardó'));
    }
    await logger.flushed;
    expect(attempts, 2);
  });

  test('Android document errors keep safe origin frames', () async {
    final dir = await Directory.systemTemp.createTemp('sonimbus-android-');
    final logger = AppErrors(() async => dir);
    AppErrors.current = logger;
    addTearDown(() async {
      AppErrors.current = null;
      await logger.flushed;
      await dir.delete(recursive: true);
    });
    final reference = AppErrors.recordPlatform(
      'files.pick',
      PlatformException(
        code: 'file-io',
        message: 'private-file.pdf',
        details: {
          'type': 'IOException',
          'frames': [
            '# Android com.example.mobile.MainActivity.read(MainActivity.kt:20)',
            '# Android content://private-file.pdf',
          ],
        },
      ),
      StackTrace.current,
    );
    await logger.flushed;
    final raw = await File('${dir.path}/${AppErrors.logName}').readAsString();
    expect(raw, contains(reference));
    expect(raw, contains('Android.IOException'));
    expect(raw, contains('MainActivity.kt:20'));
    expect(raw, isNot(contains('private-file.pdf')));
  });

  test(
    'required, optional, and formatted inputs have independent validation',
    () {
      expect(
        textError(null, field: 'Nombre', min: 1, max: 3),
        contains('Nombre'),
      );
      expect(textError('  ', field: 'Descripción', max: 3), isNull);
      expect(textError('  🌊  ', field: 'Nombre', min: 1, max: 1), isNull);
      expect(textError('cuatro', field: 'Nombre', max: 3), contains('3'));
      expect(emailError(' '), 'Escribe tu correo electrónico.');
      expect(emailError('persona@'), contains('válido'));
      expect(emailError(' persona@sonimbus.app '), isNull);
      expect(
        calendarDateError('2025-02-29', 'fecha objetivo'),
        contains('AAAA-MM-DD'),
      );
      expect(calendarDateError('2024-02-29', 'fecha objetivo'), isNull);
      expect(
        calendarDateError('2024-02-29T03:00:00', 'fecha objetivo'),
        isNotNull,
      );
      expect(
        jsonRows([
          {'id': 'a'},
        ]),
        hasLength(1),
      );
      expect(
        () => jsonRows([
          {'id': 'a'},
          null,
        ]),
        throwsFormatException,
      );
      expect(() => decodeJsonObject(utf8.encode('[]')), throwsFormatException);
    },
  );
}
