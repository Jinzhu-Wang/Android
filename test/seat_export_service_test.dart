import 'package:excel/excel.dart';
import 'package:flutter_seat_planner/models/student_models.dart';
import 'package:flutter_seat_planner/services/seat_export_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('buildSeatGridRows', () {
    test('writes the classroom grid in row-column order', () {
      final rows = buildSeatGridRows(
        layout: const ClassroomLayout(rows: 2, cols: 2),
        assignments: const [
          SeatingAssignment(
            seat: SeatPosition(row: 0, col: 0),
            student: Student(id: 's1', name: '张三', scores: []),
          ),
          SeatingAssignment(
            seat: SeatPosition(row: 1, col: 1),
            student: Student(id: 's2', name: '李四', scores: []),
          ),
        ],
      );

      expect(rows, const [
        ['张三', ''],
        ['', '李四'],
      ]);
    });

    test('leaves disabled seats empty', () {
      final rows = buildSeatGridRows(
        layout: const ClassroomLayout(
          rows: 1,
          cols: 3,
          disabledSeats: [SeatPosition(row: 0, col: 1)],
        ),
        assignments: const [
          SeatingAssignment(
            seat: SeatPosition(row: 0, col: 0),
            student: Student(id: 's1', name: '王五', scores: []),
          ),
          SeatingAssignment(
            seat: SeatPosition(row: 0, col: 1),
            student: Student(id: 's2', name: '赵六', scores: []),
          ),
          SeatingAssignment(
            seat: SeatPosition(row: 0, col: 2),
            student: Student(id: 's3', name: '钱七', scores: []),
          ),
        ],
      );

      expect(rows, const [
        ['王五', '', '钱七'],
      ]);
    });
  });

  group('buildSeatXlsxBytes', () {
    test('generates readable xlsx bytes with expected cell values', () {
      final bytes = buildSeatXlsxBytes(
        layout: const ClassroomLayout(rows: 1, cols: 2),
        assignments: const [
          SeatingAssignment(
            seat: SeatPosition(row: 0, col: 0),
            student: Student(id: 's1', name: '甲同学', scores: []),
          ),
        ],
      );

      expect(bytes, isNotEmpty);

      final workbook = Excel.decodeBytes(bytes);
      expect(workbook.tables.isNotEmpty, isTrue);

      final sheet = workbook.tables['座位表'] ?? workbook.tables.values.first;
      expect(sheet.maxRows, greaterThanOrEqualTo(1));
      expect(sheet.maxColumns, greaterThanOrEqualTo(2));
      expect(sheet.rows[0][0]?.value?.toString(), '甲同学');
      expect(sheet.rows[0][1]?.value?.toString(), '');
    });
  });
}
