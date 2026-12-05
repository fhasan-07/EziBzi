// Spreadsheet reading and column matching. Data is kept in memory only.
import 'dart:convert';
import 'package:csv/csv.dart';
import 'package:excel_plus/excel_plus.dart'
    show
        CellValue,
        DateCellValue,
        DateTimeCellValue,
        DoubleCellValue,
        Excel,
        FormulaCellValue;

class Sheet {
  Sheet(this.headers, this.rows);
  final List<String> headers;
  final List<Map<String, String>> rows;
}

Sheet _toSheet(List<List<String>> table) {
  if (table.isEmpty) throw const FormatException('The file is empty.');
  final headers = table.first.map((h) => h.trim()).toList();
  final named = headers.where((h) => h.isNotEmpty).toList();
  if (named.isEmpty) {
    throw const FormatException('The first row must contain column names.');
  }
  if (named.toSet().length != named.length) {
    throw const FormatException('Two columns have the same name.');
  }
  final rows = [
    for (final row in table.skip(1))
      if (row.any((c) => c.trim().isNotEmpty))
        {
          for (var i = 0; i < headers.length; i++)
            if (headers[i].isNotEmpty) headers[i]: i < row.length ? row[i] : ''
        }
  ];
  if (rows.isEmpty) throw const FormatException('No records were found.');
  return Sheet(named, rows);
}

Sheet readCsv(List<int> bytes) {
  String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    throw const FormatException(
        'This file is not UTF-8. In Excel, save it as "CSV UTF-8".');
  }
  if (text.startsWith('﻿')) text = text.substring(1);
  return _toSheet([
    for (final row in csv.decode(text)) [for (final c in row) '${c ?? ''}']
  ]);
}

String _two(int n) => n.toString().padLeft(2, '0');

String _cell(CellValue? value) => switch (value) {
      null => '',
      // Formulas are not calculated, so they count as missing values.
      FormulaCellValue() => '',
      DateCellValue d => '${_two(d.day)}-${_two(d.month)}-${d.year}',
      DateTimeCellValue d => '${_two(d.day)}-${_two(d.month)}-${d.year}',
      DoubleCellValue d when d.value == d.value.truncateToDouble() =>
        d.value.toStringAsFixed(0),
      _ => value.toString(),
    };

/// Reads the first sheet of an .xlsx file.
Sheet readXlsx(List<int> bytes) {
  final sheets = Excel.decodeBytes(bytes).tables.values;
  if (sheets.isEmpty) throw const FormatException('The workbook is empty.');
  return _toSheet([
    for (final row in sheets.first.rows) [for (final c in row) _cell(c?.value)]
  ]);
}

String _normal(String s) => s.toLowerCase().replaceAll(RegExp(r'[\s_\-]'), '');

/// Matches each placeholder to a column with the same name, ignoring case,
/// spaces, "_" and "-". Unmatched placeholders map to null.
Map<String, String?> autoMap(List<String> variables, List<String> headers) => {
      for (final v in variables)
        v: headers.contains(v)
            ? v
            : headers.where((h) => _normal(h) == _normal(v)).firstOrNull
    };

Map<String, String> mappedValues(
        Map<String, String> row, Map<String, String?> mapping) =>
    {for (final e in mapping.entries) e.key: row[e.value] ?? ''};

List<String> missingValues(Map<String, String> values) => [
      for (final e in values.entries)
        if (e.value.trim().isEmpty) e.key
    ];
