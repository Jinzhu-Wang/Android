import 'package:flutter_seat_planner/models/student_models.dart';
import 'package:flutter_seat_planner/services/seat_export_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('buildSeatCsv', () {
    test('writes the classroom grid in row-column order', () {
      final csv = buildSeatCsv(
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

      expect(csv, '\uFEFF张三,\n,李四\n');
    });

    test('leaves disabled seats empty and escapes csv values', () {
      final csv = buildSeatCsv(
        layout: const ClassroomLayout(
          rows: 1,
          cols: 3,
          disabledSeats: [SeatPosition(row: 0, col: 1)],
        ),
        assignments: const [
          SeatingAssignment(
            seat: SeatPosition(row: 0, col: 0),
            student: Student(id: 's1', name: '王,五', scores: []),
          ),
          SeatingAssignment(
            seat: SeatPosition(row: 0, col: 1),
            student: Student(id: 's2', name: '禁用座', scores: []),
          ),
          SeatingAssignment(
            seat: SeatPosition(row: 0, col: 2),
            student: Student(id: 's3', name: '赵"六"', scores: []),
          ),
        ],
      );

      expect(csv, '\uFEFF"王,五",,"赵""六"""\n');
    });
  });
}
