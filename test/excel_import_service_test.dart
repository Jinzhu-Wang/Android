import 'dart:convert';
import 'dart:io';

import 'package:excel/excel.dart';
import 'package:flutter_seat_planner/services/excel_import_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ExcelImportService', () {
    late ExcelImportService service;
    late List<File> createdFiles;

    setUp(() {
      service = ExcelImportService();
      createdFiles = <File>[];
    });

    tearDown(() async {
      for (final file in createdFiles) {
        if (await file.exists()) {
          await file.delete();
        }
      }
    });

    test('xlsx: 识别姓名列并导入学生', () async {
      final path = await _writeWorkbookInTestDir(
        createdFiles,
        rows: [
          _textRow(['姓名', '总分']),
          [TextCellValue('张三'), const IntCellValue(320)],
          [TextCellValue('李四'), const IntCellValue(300)],
        ],
        extension: 'xlsx',
      );

      final students = await service.importFromExcelPath(path);
      expect(students.map((s) => s.name), ['张三', '李四']);
    });

    test('csv: 识别分号分隔与引号内容', () async {
      final path = await _writeTextFile(
        createdFiles,
        extension: 'csv',
        content: 'name;Math;English\n"A,同学";90;88\nBob;85;86\n',
      );

      final students = await service.importFromExcelPath(path);
      expect(students.length, 2);
      expect(students.first.name, 'A,同学');
      expect(students.first.scores.length, 2);
    });

    test('csv: 总分优先排序（无排名时）', () async {
      final path = await _writeTextFile(
        createdFiles,
        extension: 'csv',
        content: '姓名,总分,语文,数学\n甲,260,99,99\n乙,300,80,80\n',
      );

      final students = await service.importFromExcelPath(path);
      expect(students.map((s) => s.name), ['乙', '甲']);
      expect(students.map((s) => s.rank), [1, 2]);
    });

    test('csv: 无总分时按学科求和兜底排序', () async {
      final path = await _writeTextFile(
        createdFiles,
        extension: 'csv',
        content: '姓名,语文,数学\n甲,80,81\n乙,95,96\n',
      );

      final students = await service.importFromExcelPath(path);
      expect(students.map((s) => s.name), ['乙', '甲']);
      expect(students.map((s) => s.rank), [1, 2]);
    });

    test('csv: 空姓名行跳过，非数字成绩忽略', () async {
      final path = await _writeTextFile(
        createdFiles,
        extension: 'csv',
        content: '姓名,总分,语文,数学\n,300,90,90\n王五,280,N/A,95\n赵六,abc,--,-\n',
      );

      final students = await service.importFromExcelPath(path);
      expect(students.map((s) => s.name), ['王五']);
      expect(students.single.scores.map((s) => s.subject),
          containsAll(['总分', '数学']));
      expect(
          students.single.scores.map((s) => s.subject), isNot(contains('语文')));
    });

    test('csv: 缺少姓名列时报错', () async {
      final path = await _writeTextFile(
        createdFiles,
        extension: 'csv',
        content: '学号,总分\n2026001,300\n',
      );

      await expectLater(
        service.importFromExcelPath(path),
        throwsA(
          isA<ExcelImportException>().having(
            (e) => e.message,
            'message',
            contains('姓名列'),
          ),
        ),
      );
    });

    test('csv: 没有有效学生时报错', () async {
      final path = await _writeTextFile(
        createdFiles,
        extension: 'csv',
        content: '姓名,语文,数学\n甲,N/A,--\n乙,abc,-\n',
      );

      await expectLater(
        service.importFromExcelPath(path),
        throwsA(isA<ExcelImportException>()),
      );
    });

    test('xls: 支持文本分隔格式导入', () async {
      final path = await _writeTextFile(
        createdFiles,
        extension: 'xls',
        content: 'name\tMath\tEnglish\nAlice\t92\t90\nBob\t85\t88\n',
      );

      final students = await service.importFromExcelPath(path);
      expect(students.map((s) => s.name), ['Alice', 'Bob']);
      expect(students.length, 2);
    });

    test('xls: 支持工作簿字节（xlsx重命名为xls）', () async {
      final path = await _writeWorkbookInTestDir(
        createdFiles,
        rows: [
          _textRow(['姓名', '排名', '总分']),
          [TextCellValue('甲'), const IntCellValue(2), const IntCellValue(280)],
          [TextCellValue('乙'), const IntCellValue(1), const IntCellValue(300)],
        ],
        extension: 'xls',
      );

      final students = await service.importFromExcelPath(path);
      expect(students.map((s) => s.name), ['乙', '甲']);
      expect(students.map((s) => s.rank), [1, 2]);
    });

    test('csv: 重复姓名、空单元格可导入且ID唯一', () async {
      final path = await _writeTextFile(
        createdFiles,
        extension: 'csv',
        content: '姓名,排名,总分,语文\n张三,2,290,\n张三,1,300,缺考\n李四,,280,95\n',
      );

      final students = await service.importFromExcelPath(path);
      expect(students.length, 3);
      expect(students[0].id, isNot(students[1].id));
      expect(students.map((s) => s.name), ['张三', '张三', '李四']);
    });
  });
}

List<CellValue?> _textRow(List<String> values) {
  return values.map<CellValue?>((v) => TextCellValue(v)).toList();
}

Future<String> _writeWorkbookInTestDir(
  List<File> createdFiles, {
  required List<List<Object?>> rows,
  required String extension,
}) async {
  final excel = Excel.createExcel();
  final sheet = excel['Sheet1'];
  for (final row in rows) {
    sheet.appendRow(row.map(_cellValue).toList());
  }

  final bytes = excel.encode();
  if (bytes == null) {
    throw StateError('Failed to encode test workbook.');
  }

  final testDir = Directory('test');
  if (!await testDir.exists()) {
    await testDir.create(recursive: true);
  }

  final file = File(
    '${testDir.path}/grades_${DateTime.now().microsecondsSinceEpoch}.$extension',
  );
  await file.writeAsBytes(bytes, flush: true);
  createdFiles.add(file);
  return file.path;
}

Future<String> _writeTextFile(
  List<File> createdFiles, {
  required String extension,
  required String content,
}) async {
  final testDir = Directory('test');
  if (!await testDir.exists()) {
    await testDir.create(recursive: true);
  }

  final file = File(
    '${testDir.path}/grades_${DateTime.now().microsecondsSinceEpoch}.$extension',
  );
  await file.writeAsBytes(utf8.encode(content), flush: true);
  createdFiles.add(file);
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
