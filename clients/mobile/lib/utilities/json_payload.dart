import 'dart:convert';

Map<String, dynamic> jsonObject(Object? value) {
  if (value is Map<String, dynamic>) return value;
  throw const FormatException('Expected JSON object');
}

Map<String, dynamic> decodeJsonObject(List<int> bytes) =>
    jsonObject(jsonDecode(utf8.decode(bytes)));

List<Map<String, dynamic>> jsonRows(Object? value) {
  if (value is! List) throw const FormatException('Expected JSON array');
  // Materialize before handing the rows to UI state.
  return value.map(jsonObject).toList();
}
