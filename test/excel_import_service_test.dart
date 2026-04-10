import 'dart:io';

import 'package:excel/excel.dart';
import 'package:flutter_seat_planner/services/excel_import_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ExcelImportService', () {
    late Directory tempDir;
    late ExcelImportService service;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('seat_planner_excel_');
      service = ExcelImportService();
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('imports total score and subject scores without merging them', () async {
      final path = await _writeWorkbook(tempDir, [
        _textRow(['姓名', '总分', '语文', '数学']),
        [
          TextCellValue('张三'),
          const IntCellValue(280),
          const IntCellValue(100),
          90,
        ],
        [
          TextCellValue('李四'),
          const IntCellValue(300),
          const IntCellValue(90),
          80,
        ],
      ]);

      final students = await service.importFromExcelPath(path);

      expect(students.map((student) => student.name), ['李四', '张三']);
      expect(students.map((student) => student.rank), [1, 2]);
      expect(
        students.first.scores.map((score) => score.subject),
        containsAll(['总分', '语文', '数学']),
      );
      expect(
        students.first.scores
            .firstWhere((score) => score.subject == '总分')
            .score,
        300,
      );
    });

    test('assigns rank from subject sum when total score is absent', () async {
      final path = await _writeWorkbook(tempDir, [
        _textRow(['姓名', '语文', '数学']),
        [TextCellValue('张三'), const IntCellValue(80), const IntCellValue(90)],
        [TextCellValue('李四'), const IntCellValue(95), const IntCellValue(96)],
        [
          TextCellValue('王五'),
          TextCellValue('缺考'),
          const IntCellValue(60),
        ],
      ]);

      final students = await service.importFromExcelPath(path);

      expect(students.map((student) => student.name), ['李四', '张三', '王五']);
      expect(students.map((student) => student.rank), [1, 2, 3]);
      expect(
        students.first.scores.fold<double>(
          0,
          (sum, score) => sum + score.score,
        ),
        191,
      );
    });

    test('keeps explicit rank order when every student has rank', () async {
      final path = await _writeWorkbook(tempDir, [
        _textRow(['姓名', '名次', '总分']),
        [
          TextCellValue('张三'),
          TextCellValue('第2名'),
          const IntCellValue(300),
        ],
        [TextCellValue('李四'), const IntCellValue(1), const IntCellValue(280)],
      ]);

      final students = await service.importFromExcelPath(path);

      expect(students.map((student) => student.name), ['李四', '张三']);
      expect(students.map((student) => student.rank), [1, 2]);
    });

    test('throws a readable exception when name column is missing', () async {
      final path = await _writeWorkbook(tempDir, [
        _textRow(['学号', '总分']),
        [TextCellValue('001'), const IntCellValue(300)],
      ]);

      await expectLater(
        service.importFromExcelPath(path),
        throwsA(
          isA<ExcelImportException>().having(
            (error) => error.message,
            'message',
            contains('未识别到姓名列'),
          ),
        ),
      );
    });
  });
}

List<CellValue?> _textRow(List<String> values) {
  return values.map<CellValue?>((value) => TextCellValue(value)).toList();
}

Future<String> _writeWorkbook(
  Directory tempDir,
  List<List<Object?>> rows,
) async {
  final excel = Excel.createExcel();
  final sheet = excel['Sheet1'];
  for (final row in rows) {
    sheet.appendRow(row.map(_cellValue).toList());
  }
  final bytes = excel.encode();
  if (bytes == null) {
    throw StateError('Failed to encode test workbook.');
  }
  final file = File(
    '${tempDir.path}/grades_${DateTime.now().microsecondsSinceEpoch}.xlsx',
  );
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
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
