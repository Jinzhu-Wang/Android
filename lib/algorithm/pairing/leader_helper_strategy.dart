import '../../models/student_models.dart';
import '../core/arrange_models.dart';
import '../core/constraint_models.dart';
import 'pairing_strategy.dart';

class LeaderHelperStrategy extends PairingStrategy {
  const LeaderHelperStrategy();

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
    final groupScores = {
      for (final group in availableGroups) group.groupId: 0.0,
    };

    final alternating = _alternatingProfiles(students);
    for (final profile in alternating) {
      final targetGroup =
          _pickTargetGroup(availableGroups, groupBuckets, groupScores);
      if (targetGroup == null) {
        break;
      }
      groupBuckets[targetGroup.groupId]!.add(profile);
      groupScores[targetGroup.groupId] =
          (groupScores[targetGroup.groupId] ?? 0) + profile.totalScore;
    }

    for (final group in availableGroups) {
      final bucket = groupBuckets[group.groupId] ?? <StudentProfile>[];
      final seatAssignments = _assignGroupStudents(
        students: bucket,
        seats: group.seats,
        scoreGapThreshold: config.scoreGapThreshold,
      );
      assignments.addAll(seatAssignments);
    }

    return ArrangeDraft(
      assignments: assignments,
      groups: groups,
      fixedSeatStudentMap: fixedSeatStudentMap,
      pairConstraints: pairConstraints,
      config: config,
    );
  }

  List<StudentProfile> _alternatingProfiles(List<StudentProfile> students) {
    final sorted = students.toList()
      ..sort((a, b) => b.totalScore.compareTo(a.totalScore));
    final result = <StudentProfile>[];
    var left = 0;
    var right = sorted.length - 1;
    while (left <= right) {
      result.add(sorted[left]);
      if (left != right) {
        result.add(sorted[right]);
      }
      left++;
      right--;
    }
    return result;
  }

  SeatGroup? _pickTargetGroup(
    List<SeatGroup> groups,
    Map<String, List<StudentProfile>> buckets,
    Map<String, double> groupScores,
  ) {
    SeatGroup? best;
    var bestScore = double.infinity;
    for (final group in groups) {
      final assignedCount = buckets[group.groupId]?.length ?? 0;
      if (assignedCount >= group.seats.length) {
        continue;
      }
      final totalScore = groupScores[group.groupId] ?? 0;
      final score = assignedCount * 100000 + totalScore;
      if (score < bestScore) {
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
    final availableSeats = seats.toList()
      ..sort((a, b) {
        final rowCompare = a.row.compareTo(b.row);
        if (rowCompare != 0) {
          return rowCompare;
        }
        return a.col.compareTo(b.col);
      });
    final remainingStudents = students.toList()
      ..sort((a, b) => b.totalScore.compareTo(a.totalScore));
    final deskPairs = _deskMateSeatPairs(availableSeats);
    final pairedStudentIds = <String>{};

    for (final seatPair in deskPairs) {
      final pair =
          _pickPair(remainingStudents, scoreGapThreshold, pairedStudentIds);
      if (pair == null) {
        break;
      }
      result.add(
        SeatingAssignment(seat: seatPair.$1, student: pair.$1.student),
      );
      result.add(
        SeatingAssignment(seat: seatPair.$2, student: pair.$2.student),
      );
      pairedStudentIds.add(pair.$1.student.id);
      pairedStudentIds.add(pair.$2.student.id);
    }

    final assignedSeatKeys = result
        .map((assignment) => '${assignment.seat.row}-${assignment.seat.col}')
        .toSet();
    final unpairedStudents = remainingStudents
        .where((student) => !pairedStudentIds.contains(student.student.id));
    final looseSeats = availableSeats.where((seat) {
      final key = '${seat.row}-${seat.col}';
      return !assignedSeatKeys.contains(key);
    }).toList();

    final looseStudents = unpairedStudents.toList()
      ..sort((a, b) => b.totalScore.compareTo(a.totalScore));
    for (var index = 0;
        index < looseStudents.length && index < looseSeats.length;
        index++) {
      result.add(
        SeatingAssignment(
            seat: looseSeats[index], student: looseStudents[index].student),
      );
    }

    return result;
  }

  (StudentProfile, StudentProfile)? _pickPair(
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
    final leader = available.first;
    StudentProfile? bestMate;
    var bestPenalty = double.infinity;
    for (var index = available.length - 1; index >= 1; index--) {
      final candidate = available[index];
      final gap = (leader.totalScore - candidate.totalScore).abs();
      final overThreshold = gap > scoreGapThreshold;
      final penalty = overThreshold ? gap + 100000 : gap;
      if (penalty < bestPenalty) {
        bestPenalty = penalty;
        bestMate = candidate;
      }
    }
    if (bestMate == null) {
      return null;
    }
    return (leader, bestMate);
  }

  List<(SeatPosition, SeatPosition)> _deskMateSeatPairs(
      List<SeatPosition> seats) {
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
}
