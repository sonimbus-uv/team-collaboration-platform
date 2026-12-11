import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

/// Local diagnostics. Operation names must be constants, never user input.
class AppErrors {
  AppErrors(this._directory);

  static AppErrors? current;
  static const logName = 'sonimbus-errors.jsonl';
  static const _maxBytes = 256 * 1024;
  static const _maxPending = 32;
  static int _sequence = 0;

  final Future<Directory> Function() _directory;
  Future<void> _pending = Future.value();
  int _queued = 0;

  Future<void> get flushed => _pending;

  static String record(String operation, Object error, StackTrace stack) =>
      _record(operation, error.runtimeType.toString(), stack);

  /// The Android document bridge supplies frames and a type without exception text.
  static String recordPlatform(
    String operation,
    PlatformException error,
    StackTrace stack,
  ) {
    if (error.details
        case {'type': final String type, 'frames': final List frames}
        when RegExp(r'^[A-Za-z0-9_]{1,80}$').hasMatch(type)) {
      final nativeFrames = frames
          .whereType<String>()
          .where(
            (line) =>
                RegExp(r'^# Android [a-zA-Z0-9_.$/]+\([a-zA-Z0-9_.$: ]+\)$')
                    .hasMatch(line),
          )
          .take(30);
      return _record(
        operation,
        'Android.$type',
        StackTrace.fromString([...nativeFrames, stack.toString()].join('\n')),
      );
    }
    return record(operation, error, stack);
  }

  static String _record(String operation, String type, StackTrace stack) {
    final now = DateTime.now().toUtc();
    final reference =
        '${now.microsecondsSinceEpoch.toRadixString(36)}-${++_sequence}';
    // Exception descriptions can contain credentials, URLs or server payloads.
    developer.log('$reference $operation $type', name: 'Sonimbus');
    current?._enqueue(
      jsonEncode({
        'reference': reference,
        'time': now.toIso8601String(),
        'operation': operation,
        'type': type,
        'stack': const LineSplitter()
            .convert(stack.toString())
            .where(
              (line) =>
                  line.startsWith('#') || line == '<asynchronous suspension>',
            )
            .take(60)
            .map((line) => line.length > 500 ? line.substring(0, 500) : line)
            .toList(),
      }),
    );
    return reference;
  }

  static String message(
    String operation,
    Object error,
    StackTrace stack,
    String fallback,
  ) {
    final reference = record(operation, error, stack);
    return switch (error) {
      TimeoutException() => 'La operación tardó demasiado. Inténtalo de nuevo.',
      SocketException() || http.ClientException() || WebSocketException() => 'Se perdió la conexión. Comprueba tu conexión a internet e inténtalo de nuevo.',
      HandshakeException() =>
        'No se pudo establecer una conexión segura con Sonimbus.',
      FormatException() =>
        '$fallback La respuesta recibida no es válida. Ref. $reference',
      FileSystemException() =>
        'No se pudo leer o guardar en el dispositivo. Ref. $reference',
      _ => '$fallback Ref. $reference',
    };
  }

  void _enqueue(String entry) {
    if (_queued >= _maxPending) return;
    _queued++;
    _pending = _pending.then((_) async {
      try {
        final directory = await _directory();
        await directory.create(recursive: true);
        final file = File('${directory.path}${Platform.pathSeparator}$logName');
        if (await file.exists() && await file.length() >= _maxBytes) {
          final previous = File('${file.path}.1');
          if (await previous.exists()) await previous.delete();
          await file.rename(previous.path);
        }
        await file.writeAsString(
          '$entry\n',
          mode: FileMode.append,
          flush: true,
        );
      } on FileSystemException {
        developer.log(
          'No se pudo guardar el diagnóstico local.',
          name: 'Sonimbus',
        );
      } on PlatformException {
        developer.log(
          'Almacenamiento de diagnóstico no disponible.',
          name: 'Sonimbus',
        );
      } catch (_) {
        // A failure of the last-resort sink must never re-enter the error handler.
        developer.log(
          'No se pudo completar el registro local.',
          name: 'Sonimbus',
        );
      } finally {
        _queued--;
      }
    });
  }
}
