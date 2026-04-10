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
          rankGapThreshold: config.rankGapThreshold,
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
    required int rankGapThreshold,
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
          _pickComplementPair(availableStudents, rankGapThreshold, usedIds);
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

  List<SeatingAssignment> _assignBalancedGroups({
    required List<StudentProfile> students,
    required List<SeatGroup> groups,
    required int rankGapThreshold,
  }) {
    final studentPairs = _buildComplementPairs(students, rankGapThreshold);
    return _assignPairsToGroups(
      pairs: studentPairs.$1,
      singles: studentPairs.$2,
      groups: groups,
    );
  }

  (List<(StudentProfile, StudentProfile)>, List<StudentProfile>)
      _buildComplementPairs(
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
        var score = gap <= rankGapThreshold ? 100000 - gap : -gap * 1000;
        if (leader.strongestSubject == candidate.weakestSubject) {
          score += 1000;
        }
        if (candidate.strongestSubject == leader.weakestSubject) {
          score += 1000;
        }
        if (leader.strongestSubject != candidate.strongestSubject) {
          score += 200;
        }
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
    final orderedGroups = [
      ...groups.where((group) => group.groupId != 'ungrouped'),
      ...groups.where((group) => group.groupId == 'ungrouped'),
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
        if (student == null) break;
        result.add(
          SeatingAssignment(
            seat: seat,
            student: student.student,
          ),
        );
      }
    }
    return result;
  }

  double _pairAverageRank((StudentProfile, StudentProfile) pair) {
    return (pair.$1.rankValue + pair.$2.rankValue) / 2;
  }

  (StudentProfile, StudentProfile)? _pickComplementPair(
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

    final hasPairWithinThreshold = _hasPairWithinThreshold(
      available,
      rankGapThreshold,
    );
    (StudentProfile, StudentProfile)? best;
    var bestScore = -1 << 30;
    for (var i = 0; i < available.length; i++) {
      for (var j = i + 1; j < available.length; j++) {
        final first = available[i];
        final second = available[j];
        final gap = (first.rankValue - second.rankValue).abs();
        if (hasPairWithinThreshold && gap > rankGapThreshold) {
          continue;
        }
        var score = 0;
        if (gap <= rankGapThreshold) {
          score += 500 - gap;
        } else {
          score -= gap * 1000;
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

  bool _hasPairWithinThreshold(
    List<StudentProfile> students,
    int rankGapThreshold,
  ) {
    for (var i = 0; i < students.length; i++) {
      for (var j = i + 1; j < students.length; j++) {
        final gap = (students[i].rankValue - students[j].rankValue).abs();
        if (gap <= rankGapThreshold) {
          return true;
        }
      }
    }
    return false;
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
