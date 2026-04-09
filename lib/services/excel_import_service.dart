import 'dart:io';

import 'package:excel/excel.dart';

import '../models/student_models.dart';

class ExcelImportException implements Exception {
  const ExcelImportException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ExcelImportService {
  static const _nameHeaders = {'姓名', 'name', '学生'};
  static const _rankHeaders = {'排名', 'rank', '名次'};
  static const _totalHeaders = {'总分', '总成绩', '总计'};
  static const _nonSubjectHeaders = {
    '班名',
    '班级',
    '班次',
    '学号',
    '座号',
    '考号',
    '姓名',
    'name',
    '学生',
    '排名',
    'rank',
    '名次',
    '总分',
    '总成绩',
    '总计',
  };

  Future<List<Student>> importFromExcelPath(String filePath) async {
    try {
      final bytes = await File(filePath).readAsBytes();
      final workbook = Excel.decodeBytes(bytes);

      if (workbook.tables.isEmpty) {
        throw const ExcelImportException('Excel 文件中没有可读取的工作表。');
      }

      final sheet = workbook.tables.values.first;
      if (sheet.maxRows < 2) {
        throw const ExcelImportException('Excel 数据为空，至少需要表头和一行学生数据。');
      }

      final headerMap = _buildHeaderMap(sheet);
      final nameIndex = _findColumn(headerMap, _nameHeaders);
      if (nameIndex == null) {
        throw const ExcelImportException('未识别到姓名列，请检查 Excel 表头。');
      }

      final rankIndex = _findColumn(headerMap, _rankHeaders);
      final totalIndex = _findColumn(headerMap, _totalHeaders);
      final subjectColumns = _findSubjectColumns(headerMap);

      final students = <Student>[];
      for (var row = 1; row < sheet.maxRows; row++) {
        final name = _cellString(sheet, row, nameIndex).trim();
        if (name.isEmpty) continue;

        final rank = rankIndex == null
            ? null
            : _parseRank(_cellString(sheet, row, rankIndex));

        final scores = <SubjectScore>[];
        for (final entry in subjectColumns.entries) {
          final raw = _cellString(sheet, row, entry.value);
          final score = double.tryParse(raw);
          if (score != null) {
            scores.add(SubjectScore(subject: entry.key, score: score));
          }
        }

        if (totalIndex != null) {
          final total = double.tryParse(_cellString(sheet, row, totalIndex));
          if (total != null) {
            scores.add(SubjectScore(subject: '总分', score: total));
          }
        }

        if (scores.isEmpty) continue;
        students.add(
          Student(
            id: '${name}_$row',
            name: name,
            scores: scores,
            rank: rank,
          ),
        );
      }

      if (students.isEmpty) {
        throw const ExcelImportException('没有识别到有效的学生成绩数据。');
      }

      return _assignRankIfMissing(students);
    } on ExcelImportException {
      rethrow;
    } catch (e) {
      throw ExcelImportException('导入 Excel 失败：$e');
    }
  }

  Map<String, int> _buildHeaderMap(Sheet sheet) {
    final result = <String, int>{};
    for (var col = 0; col < sheet.maxColumns; col++) {
      final key = _cellString(sheet, 0, col).trim();
      if (key.isNotEmpty) {
        result[key] = col;
      }
    }
    return result;
  }

  int? _findColumn(Map<String, int> headerMap, Set<String> aliases) {
    for (final alias in aliases) {
      final normalizedAlias = _normalizeHeader(alias);
      for (final entry in headerMap.entries) {
        if (_normalizeHeader(entry.key) == normalizedAlias) {
          return entry.value;
        }
      }
    }
    return null;
  }

  Map<String, int> _findSubjectColumns(Map<String, int> headerMap) {
    final excluded = _nonSubjectHeaders.map(_normalizeHeader).toSet();
    final subjects = <String, int>{};
    for (final entry in headerMap.entries) {
      if (!excluded.contains(_normalizeHeader(entry.key))) {
        subjects[entry.key] = entry.value;
      }
    }
    return subjects;
  }

  String _normalizeHeader(String value) {
    return value.trim().toLowerCase().replaceAll(' ', '');
  }

  String _cellString(Sheet sheet, int row, int col) {
    try {
      if (row >= sheet.maxRows || col >= sheet.maxColumns) {
        return '';
      }

      final rowCells = sheet.rows[row];
      if (col >= rowCells.length) {
        return '';
      }

      final data = rowCells[col];
      if (data == null) {
        return '';
      }
      return data.value?.toString() ?? '';
    } catch (e) {
      throw ExcelImportException('读取单元格失败（第 ${row + 1} 行，第 ${col + 1} 列）：$e');
    }
  }

  int? _parseRank(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final direct = int.tryParse(trimmed.split('.').first);
    if (direct != null) return direct;

    final match = RegExp(r'\d+').firstMatch(trimmed);
    if (match == null) return null;
    return int.tryParse(match.group(0)!);
  }

  List<Student> _assignRankIfMissing(List<Student> students) {
    if (students.isEmpty) return students;

    if (students.every((s) => s.rank != null)) {
      final ranked = [...students]
        ..sort((a, b) => (a.rank ?? (1 << 20)).compareTo(b.rank ?? (1 << 20)));
      return ranked;
    }

    final hasTotalScore = students.any(
      (s) => s.scores.any((score) => score.subject == '总分'),
    );

    final ranked = [...students]..sort((a, b) {
        if (hasTotalScore) {
          final scoreA = a.scores
              .firstWhere(
                (s) => s.subject == '总分',
                orElse: () => const SubjectScore(subject: '', score: -1),
              )
              .score;
          final scoreB = b.scores
              .firstWhere(
                (s) => s.subject == '总分',
                orElse: () => const SubjectScore(subject: '', score: -1),
              )
              .score;
          return scoreB.compareTo(scoreA);
        }

        final sumA = a.scores
            .where((s) => s.subject != '总分')
            .fold<double>(0, (sum, s) => sum + s.score);
        final sumB = b.scores
            .where((s) => s.subject != '总分')
            .fold<double>(0, (sum, s) => sum + s.score);
        return sumB.compareTo(sumA);
      });

    return [
      for (var i = 0; i < ranked.length; i++) ranked[i].copyWith(rank: i + 1),
    ];
  }
}
