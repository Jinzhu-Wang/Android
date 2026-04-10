import '../../models/student_models.dart';
import '../core/arrange_models.dart';
import '../core/constraint_models.dart';
import 'pairing_strategy.dart';

class SubjectComplementStrategy extends PairingStrategy {
  const SubjectComplementStrategy();

  @override
  ArrangeDraft arrange({
    required List<StudentProfile> students,
    required List<SeatGroup> groups,
    required List<SeatingAssignment> lockedAssignments,
    required ArrangeConfig config,
    required Map<String, String> fixedSeatStudentMap,
    required List<StudentPairConstraint> pairConstraints,
  }) {
    final assignments = [...lockedAssignments];
    final lockedSeatKeys = lockedAssignments
        .map((assignment) => '${assignment.seat.row}-${assignment.seat.col}')
        .toSet();
    final availableGroups = groups
        .map(
          (group) => SeatGroup(
            groupId: group.groupId,
            seats: group.seats.where((seat) {
              final key = '${seat.row}-${seat.col}';
              return !lockedSeatKeys.contains(key);
            }).toList(),
          ),
        )
        .toList();

    final groupBuckets = {
      for (final group in availableGroups) group.groupId: <StudentProfile>[],
    };
    for (final profile in students) {
      final targetGroup =
          _pickDiverseGroup(availableGroups, groupBuckets, profile);
      if (targetGroup == null) {
        break;
      }
      groupBuckets[targetGroup.groupId]!.add(profile);
    }

    for (final group in availableGroups) {
      final groupStudents = groupBuckets[group.groupId] ?? <StudentProfile>[];
      assignments.addAll(
        _assignGroupStudents(
          students: groupStudents,
          seats: group.seats,
          scoreGapThreshold: config.scoreGapThreshold,
        ),
      );
    }

    return ArrangeDraft(
      assignments: assignments,
      groups: groups,
      fixedSeatStudentMap: fixedSeatStudentMap,
      pairConstraints: pairConstraints,
      config: config,
    );
  }

  SeatGroup? _pickDiverseGroup(
    List<SeatGroup> groups,
    Map<String, List<StudentProfile>> buckets,
    StudentProfile profile,
  ) {
    SeatGroup? best;
    var bestScore = -1 << 30;
    for (final group in groups) {
      final bucket = buckets[group.groupId] ?? <StudentProfile>[];
      if (bucket.length >= group.seats.length) {
        continue;
      }
      final subjectSet = bucket.map((item) => item.strongestSubject).toSet();
      var score = 0;
      if (!subjectSet.contains(profile.strongestSubject)) {
        score += 1000;
      }
      score -= bucket.length * 100;
      final totalScore = bucket.fold<double>(
        0,
        (sum, item) => sum + item.totalScore,
      );
      score -= totalScore.round();
      if (score > bestScore) {
        bestScore = score;
        best = group;
      }
    }
    return best;
  }

  List<SeatingAssignment> _assignGroupStudents({
    required List<StudentProfile> students,
    required List<SeatPosition> seats,
    required double scoreGapThreshold,
  }) {
    final result = <SeatingAssignment>[];
    final sortedSeats = seats.toList()
      ..sort((a, b) {
        final rowCompare = a.row.compareTo(b.row);
        if (rowCompare != 0) {
          return rowCompare;
        }
        return a.col.compareTo(b.col);
      });
    final availableStudents = students.toList();
    final seatPairs = _deskMateSeatPairs(sortedSeats);
    final usedIds = <String>{};

    for (final seatPair in seatPairs) {
      final pair =
          _pickComplementPair(availableStudents, scoreGapThreshold, usedIds);
      if (pair == null) {
        break;
      }
      result
          .add(SeatingAssignment(seat: seatPair.$1, student: pair.$1.student));
      result
          .add(SeatingAssignment(seat: seatPair.$2, student: pair.$2.student));
      usedIds.add(pair.$1.student.id);
      usedIds.add(pair.$2.student.id);
    }

    final assignedSeatKeys = result
        .map((assignment) => '${assignment.seat.row}-${assignment.seat.col}')
        .toSet();
    final looseStudents = availableStudents
        .where((student) => !usedIds.contains(student.student.id))
        .toList()
      ..sort((a, b) => b.totalScore.compareTo(a.totalScore));
    final looseSeats = sortedSeats.where((seat) {
      final key = '${seat.row}-${seat.col}';
      return !assignedSeatKeys.contains(key);
    }).toList();

    for (var index = 0;
        index < looseStudents.length && index < looseSeats.length;
        index++) {
      result.add(SeatingAssignment(
          seat: looseSeats[index], student: looseStudents[index].student));
    }
    return result;
  }

  (StudentProfile, StudentProfile)? _pickComplementPair(
    List<StudentProfile> students,
    double scoreGapThreshold,
    Set<String> excludedIds,
  ) {
    final available = students
        .where((student) => !excludedIds.contains(student.student.id))
        .toList();
    if (available.length < 2) {
      return null;
    }

    (StudentProfile, StudentProfile)? best;
    var bestScore = -1 << 30;
    for (var i = 0; i < available.length; i++) {
      for (var j = i + 1; j < available.length; j++) {
        final first = available[i];
        final second = available[j];
        final gap = (first.totalScore - second.totalScore).abs();
        var score = 0;
        if (gap <= scoreGapThreshold) {
          score += 500;
        } else {
          score -= gap.round();
        }
        if (first.strongestSubject == second.weakestSubject) {
          score += 1000;
        }
        if (second.strongestSubject == first.weakestSubject) {
          score += 1000;
        }
        if (first.strongestSubject != second.strongestSubject) {
          score += 200;
        }
        if (score > bestScore) {
          bestScore = score;
          best = (first, second);
        }
      }
    }
    return best;
  }

  List<(SeatPosition, SeatPosition)> _deskMateSeatPairs(
      List<SeatPosition> seats) {
    final rowMap = <int, List<SeatPosition>>{};
    for (final seat in seats) {
      rowMap.putIfAbsent(seat.row, () => <SeatPosition>[]).add(seat);
    }
    final pairs = <(SeatPosition, SeatPosition)>[];
    for (final rowSeats in rowMap.values) {
      rowSeats.sort((a, b) => a.col.compareTo(b.col));
      for (var index = 0; index < rowSeats.length - 1; index++) {
        final left = rowSeats[index];
        final right = rowSeats[index + 1];
        if ((left.col - right.col).abs() == 1) {
          pairs.add((left, right));
          index++;
        }
      }
    }
    return pairs;
  }
}
