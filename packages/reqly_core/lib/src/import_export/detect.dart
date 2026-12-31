import 'dart:convert';

import 'package:yaml/yaml.dart';

import 'bundle.dart';
import 'openapi/openapi_importer.dart';
import 'postman/postman_importer.dart';
import 'reqly/reqly_format.dart';

/// Detects the format of [text] from its content and imports it. Throws
/// [ImportException] with a reason when it cannot. Runs no code from the file
/// and fetches nothing.
Bundle importText(String text, {OpenApiGrouping grouping = OpenApiGrouping.tags}) {
  if (utf8.encode(text).length > ImportLimits.maxBytes) {
    throw const ImportException('This file is too large to import. The limit is 20 MB.');
  }
  final doc = decodeDocument(text);
  if (doc case {'reqly': _}) return ReqlyImporter.parse(doc);
  if (doc case {'openapi': _}) return OpenApiImporter.parse(doc, grouping: grouping);
  if (doc case {'swagger': _}) {
    throw const ImportException('Swagger 2.0 files are not supported. Convert the file to OpenAPI 3 first.');
  }
  if (doc case {'info': final Map<String, Object?> info} when '${info['schema'] ?? ''}'.contains('getpostman.com')) {
    return PostmanImporter.parse(doc);
  }
  if (doc.containsKey('_postman_variable_scope') || (doc['values'] is List && doc['name'] is String)) {
    return PostmanEnvironmentImporter.parse(doc);
  }
  if (doc case {'info': Map<Object?, Object?>(), 'item': List<Object?>()}) return PostmanImporter.parse(doc);
  throw const ImportException(
    'This is not a file Reqly can import. Supported: Postman collections and environments, OpenAPI 3, Reqly exports.',
  );
}

/// JSON, or YAML when it is not JSON, as plain maps and lists.
Map<String, Object?> decodeDocument(String text) {
  final trimmed = text.trimLeft();
  Object? value;
  if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
    try {
      value = jsonDecode(text);
    } on FormatException catch (e) {
      throw ImportException('The file is not valid JSON: ${e.message}.');
    }
  } else {
    try {
      value = _plain(loadYaml(text));
    } on YamlException catch (e) {
      throw ImportException('The file is not valid JSON or YAML: ${e.message}.');
    }
  }
  if (value is! Map) throw const ImportException('The file does not hold an object at the top level.');
  return value.cast<String, Object?>();
}

Object? _plain(Object? v, [int depth = 0]) {
  if (depth > 200) throw const ImportException('The file is nested too deeply.');
  if (v is YamlMap) return {for (final e in v.entries) '${e.key}': _plain(e.value, depth + 1)};
  if (v is YamlList) return [for (final e in v) _plain(e, depth + 1)];
  return v;
}
