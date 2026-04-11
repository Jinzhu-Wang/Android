import 'dart:io';

import 'package:excel/excel.dart';

void main() async {
  final outputDir = Directory('test/manual_excel_cases');
  if (!await outputDir.exists()) {
    await outputDir.create(recursive: true);
  }

  await _writeWorkbook(
    outputDir,
    '01_name_header_variants.xlsx',
    [
      _textRow([' Name ', '总分', '语文', '数学']),
      [TextCellValue('Alice'), const IntCellValue(300), const IntCellValue(95), const IntCellValue(90)],
      [TextCellValue('Bob'), const IntCellValue(280), const IntCellValue(88), const IntCellValue(85)],
    ],
  );

  await _writeWorkbook(
    outputDir,
    '02_rank_header_and_formats.xlsx',
    [
      _textRow(['姓名', ' Rank ', '总分', '英语']),
      [TextCellValue('张三'), TextCellValue('第2名'), const IntCellValue(290), const IntCellValue(92)],
      [TextCellValue('李四'), TextCellValue('1.0'), const IntCellValue(285), const IntCellValue(94)],
      [TextCellValue('王五'), TextCellValue('3名'), const IntCellValue(270), const IntCellValue(89)],
    ],
  );

  await _writeWorkbook(
    outputDir,
    '03_total_score_priority.xlsx',
    [
      _textRow(['姓名', '总分', '语文', '数学', '英语']),
      [TextCellValue('A同学'), const IntCellValue(260), const IntCellValue(98), const IntCellValue(99), const IntCellValue(97)],
      [TextCellValue('B同学'), const IntCellValue(300), const IntCellValue(80), const IntCellValue(81), const IntCellValue(82)],
      [TextCellValue('C同学'), const IntCellValue(280), const IntCellValue(91), const IntCellValue(90), const IntCellValue(92)],
    ],
  );

  await _writeWorkbook(
    outputDir,
    '04_subject_sum_fallback.xlsx',
    [
      _textRow(['姓名', '语文', '数学', '英语']),
      [TextCellValue('甲'), const IntCellValue(80), const IntCellValue(81), const IntCellValue(82)],
      [TextCellValue('乙'), const IntCellValue(95), const IntCellValue(96), const IntCellValue(97)],
      [TextCellValue('丙'), const IntCellValue(90), const IntCellValue(91), const IntCellValue(92)],
    ],
  );

  await _writeWorkbook(
    outputDir,
    '05_empty_names_and_invalid_scores.xlsx',
    [
      _textRow(['姓名', '总分', '语文', '数学']),
      [TextCellValue(''), const IntCellValue(300), const IntCellValue(95), const IntCellValue(90)],
      [null, const IntCellValue(280), const IntCellValue(88), const IntCellValue(85)],
      [TextCellValue('有效学生1'), TextCellValue('缺考'), const IntCellValue(90), TextCellValue('--')],
      [TextCellValue('有效学生2'), const IntCellValue(275), TextCellValue('N/A'), const IntCellValue(86)],
    ],
  );

  await _writeWorkbook(
    outputDir,
    '06_missing_name_header_should_fail.xlsx',
    [
      _textRow(['学号', '总分', '语文']),
      [TextCellValue('2026001'), const IntCellValue(300), const IntCellValue(95)],
      [TextCellValue('2026002'), const IntCellValue(280), const IntCellValue(88)],
    ],
  );

  await _writeWorkbook(
    outputDir,
    '07_duplicate_names_mixed_formats.xlsx',
    [
      _textRow(['姓名', '排名', '总分', '语文']),
      [TextCellValue('张三'), TextCellValue('第2名'), const IntCellValue(290), const IntCellValue(90)],
      [TextCellValue('张三'), TextCellValue('1.0'), const IntCellValue(300), TextCellValue('缺考')],
      [TextCellValue('李四'), TextCellValue('无排名'), const IntCellValue(280), const IntCellValue(95)],
      [TextCellValue('王五'), const IntCellValue(4), TextCellValue('N/A'), const IntCellValue(80)],
    ],
  );

  stdout.writeln('Generated Excel files at: ${outputDir.path}');
}

List<CellValue?> _textRow(List<String> values) {
  return values.map<CellValue?>((value) => TextCellValue(value)).toList();
}

Future<void> _writeWorkbook(
  Directory outputDir,
  String fileName,
  List<List<Object?>> rows,
) async {
  final excel = Excel.createExcel();
  final sheet = excel['Sheet1'];
  for (final row in rows) {
    sheet.appendRow(row.map(_cellValue).toList());
  }

  final bytes = excel.encode();
  if (bytes == null) {
    throw StateError('Failed to encode workbook: $fileName');
  }

  final file = File('${outputDir.path}/$fileName');
  await file.writeAsBytes(bytes, flush: true);
}

CellValue? _cellValue(Object? value) {
  return switch (value) {
    null => null,
    CellValue() => value,
    String() => TextCellValue(value),
    int() => IntCellValue(value),
    double() => DoubleCellValue(value),
    _ => TextCellValue(value.toString()),
  };
}
