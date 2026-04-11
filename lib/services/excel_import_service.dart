import 'dart:convert';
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
  static const _nameHeaders = {'姓名', '学生', '学生姓名', 'name'};
  static const _rankHeaders = {'排名', '名次', 'rank'};
  static const _totalHeaders = {
    '总分',
    '总成绩',
    '总成绩分',
    '总分数',
    'total',
    'totalscore',
    'total_score',
  };
  static const _nonSubjectHeaders = {
    '学号',
    '学生id',
    'studentid',
    'id',
    ..._nameHeaders,
    ..._rankHeaders,
    ..._totalHeaders,
  };

  Future<List<Student>> importFromExcelPath(String filePath) async {
    try {
      final bytes = await File(filePath).readAsBytes();
      final extension = _extensionOf(filePath);

      switch (extension) {
        case 'xlsx':
          return _importFromWorkbookBytes(bytes);
        case 'csv':
          return _importFromDelimitedText(bytes);
        case 'xls':
          return _importFromXls(bytes);
        default:
          throw const ExcelImportException(
            '暂不支持该文件格式，请使用 .xlsx、.xls 或 .csv',
          );
      }
    } on ExcelImportException catch (e) {
      throw ExcelImportException(_withXlsxSuggestion(e.message));
    } catch (e) {
      throw ExcelImportException(_withXlsxSuggestion('导入文件失败：$e'));
    }
  }

  String _withXlsxSuggestion(String message) {
    const tip = '建议优先使用 .xlsx 格式重新导出后再导入。';
    if (message.contains('.xlsx') || message.contains('xlsx')) {
      return message;
    }
    return '$message $tip';
  }

  String _extensionOf(String filePath) {
    final dotIndex = filePath.lastIndexOf('.');
    if (dotIndex < 0 || dotIndex >= filePath.length - 1) {
      return '';
    }
    return filePath.substring(dotIndex + 1).toLowerCase();
  }

  List<Student> _importFromXls(List<int> bytes) {
    try {
      return _importFromWorkbookBytes(bytes);
    } catch (_) {
      return _importFromDelimitedText(bytes);
    }
  }

  List<Student> _importFromWorkbookBytes(List<int> bytes) {
    final workbook = Excel.decodeBytes(bytes);
    if (workbook.tables.isEmpty) {
      throw const ExcelImportException('Excel 文件为空，未识别到有效数据表。');
    }

    final sheet = workbook.tables.values.first;
    if (sheet.maxRows < 2) {
      throw const ExcelImportException('Excel 数据行不足，至少需要表头和一行学生数据。');
    }

    final headerRow = <String>[
      for (var col = 0; col < sheet.maxColumns; col++)
        _cellString(sheet, 0, col),
    ];
    final rows = <List<String>>[
      for (var row = 1; row < sheet.maxRows; row++)
        [
          for (var col = 0; col < sheet.maxColumns; col++)
            _cellString(sheet, row, col),
        ],
    ];

    return _buildStudentsFromRows(
      headerMap: _buildHeaderMapFromHeaderRow(headerRow),
      rows: rows,
    );
  }

  List<Student> _importFromDelimitedText(List<int> bytes) {
    final content = _decodeTextBytes(bytes).replaceFirst('\uFEFF', '');
    final normalized = content.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = const LineSplitter()
        .convert(normalized)
        .where((line) => line.trim().isNotEmpty)
        .toList();

    if (lines.length < 2) {
      throw const ExcelImportException('Excel 数据行不足，至少需要表头和一行学生数据。');
    }

    final delimiter = _detectDelimiter(lines.first);
    final headerRow = _parseDelimitedLine(lines.first, delimiter);
    final rows = <List<String>>[
      for (var i = 1; i < lines.length; i++)
        _parseDelimitedLine(lines[i], delimiter),
    ];

    return _buildStudentsFromRows(
      headerMap: _buildHeaderMapFromHeaderRow(headerRow),
      rows: rows,
    );
  }

  String _decodeTextBytes(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return latin1.decode(bytes);
    }
  }

  Map<String, int> _buildHeaderMapFromHeaderRow(List<String> headerRow) {
    final result = <String, int>{};
    for (var col = 0; col < headerRow.length; col++) {
      final key = headerRow[col].trim();
      if (key.isNotEmpty) {
        result[key] = col;
      }
    }
    return result;
  }

  List<Student> _buildStudentsFromRows({
    required Map<String, int> headerMap,
    required List<List<String>> rows,
  }) {
    final nameIndex = _findColumn(headerMap, _nameHeaders);
    if (nameIndex == null) {
      throw const ExcelImportException('未找到姓名列，请检查 Excel/CSV 表头。');
    }

    final rankIndex = _findColumn(headerMap, _rankHeaders);
    final totalIndex = _findColumn(headerMap, _totalHeaders);
    final subjectColumns = _findSubjectColumns(headerMap);

    final students = <Student>[];
    for (var row = 0; row < rows.length; row++) {
      final current = rows[row];
      final name = _valueAt(current, nameIndex).trim();
      if (name.isEmpty) continue;

      final rank =
          rankIndex == null ? null : _parseRank(_valueAt(current, rankIndex));

      final scores = <SubjectScore>[];
      for (final entry in subjectColumns.entries) {
        final score = _parseScore(_valueAt(current, entry.value));
        if (score != null) {
          scores.add(SubjectScore(subject: entry.key, score: score));
        }
      }

      if (totalIndex != null) {
        final total = _parseScore(_valueAt(current, totalIndex));
        if (total != null) {
          scores.add(SubjectScore(subject: '总分', score: total));
        }
      }

      if (scores.isEmpty) continue;

      students.add(
        Student(
          id: '${name}_${row + 1}',
          name: name,
          scores: scores,
          rank: rank,
        ),
      );
    }

    if (students.isEmpty) {
      throw const ExcelImportException('未识别到有效学生成绩数据。');
    }

    return _assignRankIfMissing(students);
  }

  int? _findColumn(Map<String, int> headerMap, Set<String> aliases) {
    final normalizedAliases = aliases.map(_normalizeHeader).toSet();
    for (final entry in headerMap.entries) {
      if (normalizedAliases.contains(_normalizeHeader(entry.key))) {
        return entry.value;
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
    return value
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), '')
        .replaceAll('（', '(')
        .replaceAll('）', ')');
  }

  String _cellString(Sheet sheet, int row, int col) {
    if (row >= sheet.maxRows || col >= sheet.maxColumns) {
      return '';
    }
    final rowCells = sheet.rows[row];
    if (col >= rowCells.length) {
      return '';
    }
    final data = rowCells[col];
    return data?.value?.toString() ?? '';
  }

  String _valueAt(List<String> row, int index) {
    if (index < 0 || index >= row.length) {
      return '';
    }
    return row[index];
  }

  int _detectDelimiter(String headerLine) {
    final comma = _countChar(headerLine, ',');
    final semicolon = _countChar(headerLine, ';');
    final tab = _countChar(headerLine, '\t');

    if (tab >= comma && tab >= semicolon && tab > 0) {
      return '\t'.codeUnitAt(0);
    }
    if (semicolon > comma) {
      return ';'.codeUnitAt(0);
    }
    return ','.codeUnitAt(0);
  }

  int _countChar(String text, String char) {
    var count = 0;
    for (var i = 0; i < text.length; i++) {
      if (text[i] == char) count++;
    }
    return count;
  }

  List<String> _parseDelimitedLine(String line, int delimiterCode) {
    final values = <String>[];
    final current = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < line.length; i++) {
      final code = line.codeUnitAt(i);
      if (code == 34) {
        if (inQuotes && i + 1 < line.length && line.codeUnitAt(i + 1) == 34) {
          current.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
        continue;
      }

      if (!inQuotes && code == delimiterCode) {
        values.add(current.toString().trim());
        current.clear();
        continue;
      }

      current.writeCharCode(code);
    }
    values.add(current.toString().trim());
    return values;
  }

  double? _parseScore(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    return double.tryParse(trimmed.replaceAll(',', ''));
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

    if (students.every((student) => student.rank != null)) {
      final ranked = [...students]
        ..sort((a, b) => (a.rank ?? (1 << 20)).compareTo(b.rank ?? (1 << 20)));
      return ranked;
    }

    final hasTotalScore = students
        .any((student) => student.scores.any((score) => score.subject == '总分'));

    final ranked = [...students]..sort((a, b) {
        if (hasTotalScore) {
          final scoreA = a.scores
              .firstWhere(
                (score) => score.subject == '总分',
                orElse: () => const SubjectScore(subject: '', score: -1),
              )
              .score;
          final scoreB = b.scores
              .firstWhere(
                (score) => score.subject == '总分',
                orElse: () => const SubjectScore(subject: '', score: -1),
              )
              .score;
          return scoreB.compareTo(scoreA);
        }

        final sumA = a.scores
            .where((score) => score.subject != '总分')
            .fold<double>(0, (sum, score) => sum + score.score);
        final sumB = b.scores
            .where((score) => score.subject != '总分')
            .fold<double>(0, (sum, score) => sum + score.score);
        return sumB.compareTo(sumA);
      });

    return [
      for (var i = 0; i < ranked.length; i++) ranked[i].copyWith(rank: i + 1),
    ];
  }
}
