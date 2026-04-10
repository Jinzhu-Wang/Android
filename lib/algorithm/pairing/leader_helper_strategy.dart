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

    if (availableGroups.length > 1) {
      assignments.addAll(
        _assignBalancedGroups(
          students: students,
          groups: availableGroups,
          rankGapThreshold: config.rankGapThreshold,
        ),
      );
      return ArrangeDraft(
        assignments: assignments,
        groups: groups,
        fixedSeatStudentMap: fixedSeatStudentMap,
        pairConstraints: pairConstraints,
        config: config,
      );
    }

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
        rankGapThreshold: config.rankGapThreshold,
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
    required int rankGapThreshold,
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
          _pickPair(remainingStudents, rankGapThreshold, pairedStudentIds);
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

  List<SeatingAssignment> _assignBalancedGroups({
    required List<StudentProfile> students,
    required List<SeatGroup> groups,
    required int rankGapThreshold,
  }) {
    final studentPairs = _buildLeaderHelperPairs(students, rankGapThreshold);
    return _assignPairsToGroups(
      pairs: studentPairs.$1,
      singles: studentPairs.$2,
      groups: groups,
    );
  }

  (List<(StudentProfile, StudentProfile)>, List<StudentProfile>)
      _buildLeaderHelperPairs(
    List<StudentProfile> students,
    int rankGapThreshold,
  ) {
    final remaining = students.toList()
      ..sort((a, b) => a.rankValue.compareTo(b.rankValue));
    final pairs = <(StudentProfile, StudentProfile)>[];
    while (remaining.length >= 2) {
      final leader = remaining.removeAt(0);
      var bestIndex = -1;
      var bestScore = -1 << 30;
      for (var index = 0; index < remaining.length; index++) {
        final candidate = remaining[index];
        final gap = (leader.rankValue - candidate.rankValue).abs();
        final score = gap <= rankGapThreshold ? 100000 + gap : -gap;
        if (score > bestScore) {
          bestScore = score;
          bestIndex = index;
        }
      }
      if (bestIndex == -1) {
        remaining.insert(0, leader);
        break;
      }
      pairs.add((leader, remaining.removeAt(bestIndex)));
    }
    return (pairs, remaining);
  }

  List<SeatingAssignment> _assignPairsToGroups({
    required List<(StudentProfile, StudentProfile)> pairs,
    required List<StudentProfile> singles,
    required List<SeatGroup> groups,
  }) {
    final result = <SeatingAssignment>[];
    final pairQueue = pairs.toList()
      ..sort((a, b) => _pairAverageRank(a).compareTo(_pairAverageRank(b)));
    final remainingSingles = singles.toList()
      ..sort((a, b) => a.rankValue.compareTo(b.rankValue));
    final regularGroups = groups.where((group) => group.groupId != 'ungrouped');
    final orderedGroups = [
      ...regularGroups,
      ...groups.where((group) => group.groupId == 'ungrouped')
    ];

    StudentProfile? nextLooseStudent() {
      if (remainingSingles.isNotEmpty) {
        return remainingSingles.removeAt(0);
      }
      if (pairQueue.isEmpty) {
        return null;
      }
      final pair = pairQueue.removeAt(0);
      remainingSingles.add(pair.$2);
      return pair.$1;
    }

    for (final group in orderedGroups) {
      final seats = group.seats.toList()
        ..sort((a, b) {
          final rowCompare = a.row.compareTo(b.row);
          if (rowCompare != 0) return rowCompare;
          return a.col.compareTo(b.col);
        });
      final deskPairs = _deskMateSeatPairs(seats);
      final usedSeatKeys = <String>{};

      for (var index = 0;
          index < deskPairs.length && pairQueue.isNotEmpty;
          index++) {
        final pair =
            index.isEven ? pairQueue.removeAt(0) : pairQueue.removeLast();
        final seatPair = deskPairs[index];
        result.add(
          SeatingAssignment(seat: seatPair.$1, student: pair.$1.student),
        );
        result.add(
          SeatingAssignment(seat: seatPair.$2, student: pair.$2.student),
        );
        usedSeatKeys.add('${seatPair.$1.row}-${seatPair.$1.col}');
        usedSeatKeys.add('${seatPair.$2.row}-${seatPair.$2.col}');
      }

      final looseSeats = seats.where(
        (seat) => !usedSeatKeys.contains('${seat.row}-${seat.col}'),
      );
      for (final seat in looseSeats) {
        final student = nextLooseStudent();
        if (student == null) {
          break;
        }
        result.add(SeatingAssignment(seat: seat, student: student.student));
      }
    }
    return result;
  }

  double _pairAverageRank((StudentProfile, StudentProfile) pair) {
    return (pair.$1.rankValue + pair.$2.rankValue) / 2;
  }

  (StudentProfile, StudentProfile)? _pickPair(
    List<StudentProfile> students,
    int rankGapThreshold,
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
    var bestScore = -1 << 30;
    for (var index = available.length - 1; index >= 1; index--) {
      final candidate = available[index];
      final gap = (leader.rankValue - candidate.rankValue).abs();
      final score = gap <= rankGapThreshold ? 100000 + gap : -gap;
      if (score > bestScore) {
        bestScore = score;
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
