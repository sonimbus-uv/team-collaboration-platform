import 'package:flutter/material.dart' show StringCharacters;

String? textError(
  String? input, {
  required String field,
  required int max,
  int min = 0,
}) {
  final value = input?.trim() ?? '';
  if (min > 0 && value.isEmpty) return 'Completa el campo $field.';
  final length = value.characters.length;
  if (length < min) return 'El campo $field necesita al menos $min caracteres.';
  if (length > max) return 'El campo $field admite hasta $max caracteres.';
  return null;
}

String? calendarDateError(String? input, String field) {
  final value = input?.trim() ?? '';
  if (value.isEmpty) return null;
  final date = DateTime.tryParse(value);
  if (date?.toIso8601String().split('T').first == value &&
      RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    return null;
  }
  return 'Introduce una $field válida con formato AAAA-MM-DD.';
}
