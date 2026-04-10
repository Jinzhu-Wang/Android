import '../../models/student_models.dart';

enum SeatRelation { deskMate, frontBack, other }

String seatKey(SeatPosition seat) => '${seat.row}-${seat.col}';

SeatPosition? seatFromKey(String key) {
  final parts = key.split('-');
  if (parts.length != 2) return null;
  final row = int.tryParse(parts[0]);
  final col = int.tryParse(parts[1]);
  if (row == null || col == null) return null;
  return SeatPosition(row: row, col: col);
}

int compareSeatKey(String a, String b) {
  final seatA = seatFromKey(a);
  final seatB = seatFromKey(b);
  if (seatA == null || seatB == null) return a.compareTo(b);
  final rowCompare = seatA.row.compareTo(seatB.row);
  if (rowCompare != 0) return rowCompare;
  return seatA.col.compareTo(seatB.col);
}

int compareSeatPosition(SeatPosition a, SeatPosition b) {
  final rowCompare = a.row.compareTo(b.row);
  if (rowCompare != 0) return rowCompare;
  return a.col.compareTo(b.col);
}

SeatRelation seatRelation(SeatPosition a, SeatPosition b) {
  if (a.row == b.row && (a.col - b.col).abs() == 1) {
    return SeatRelation.deskMate;
  }
  if (a.col == b.col && (a.row - b.row).abs() == 1) {
    return SeatRelation.frontBack;
  }
  return SeatRelation.other;
}

List<(SeatPosition, SeatPosition)> deskMateSeatPairs(List<SeatPosition> seats) {
  final seatByRow = <int, List<SeatPosition>>{};
  for (final seat in seats) {
    seatByRow.putIfAbsent(seat.row, () => <SeatPosition>[]).add(seat);
  }

  final pairs = <(SeatPosition, SeatPosition)>[];
  for (final rowSeats in seatByRow.values) {
    rowSeats.sort((a, b) => a.col.compareTo(b.col));
    for (var index = 0; index < rowSeats.length - 1; index++) {
      final current = rowSeats[index];
      final next = rowSeats[index + 1];
      if ((current.col - next.col).abs() == 1) {
        pairs.add((current, next));
        index++;
      }
    }
  }
  return pairs;
}

List<(SeatingAssignment, SeatingAssignment)> deskMateAssignmentPairs(
  List<SeatingAssignment> assignments,
) {
  final pairs = <(SeatingAssignment, SeatingAssignment)>[];
  for (var i = 0; i < assignments.length; i++) {
    for (var j = i + 1; j < assignments.length; j++) {
      if (seatRelation(assignments[i].seat, assignments[j].seat) ==
          SeatRelation.deskMate) {
        pairs.add((assignments[i], assignments[j]));
      }
    }
  }
  return pairs;
}
