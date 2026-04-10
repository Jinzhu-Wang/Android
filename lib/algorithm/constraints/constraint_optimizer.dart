import '../../models/student_models.dart';
import '../core/arrange_models.dart';
import '../core/constraint_models.dart';

abstract class ConstraintOptimizer {
  const ConstraintOptimizer();

  ArrangeDraft optimize(ArrangeDraft draft);
}

class FixedSeatOptimizer extends ConstraintOptimizer {
  const FixedSeatOptimizer();

  @override
  ArrangeDraft optimize(ArrangeDraft draft) {
    final assignments = draft.assignments.toList()
      ..sort((a, b) {
        final rowCompare = a.seat.row.compareTo(b.seat.row);
        if (rowCompare != 0) {
          return rowCompare;
        }
        return a.seat.col.compareTo(b.seat.col);
      });
    return draft.copyWith(assignments: assignments);
  }
}

class ScoreGapOptimizer extends ConstraintOptimizer {
  const ScoreGapOptimizer();

  @override
  ArrangeDraft optimize(ArrangeDraft draft) {
    var assignments = draft.assignments.toList();
    final lockedSeatKeys = draft.fixedSeatStudentMap.keys.toSet();
    final rankMap = _rankMap(assignments);

    for (var iteration = 0; iteration < assignments.length; iteration++) {
      final next = _bestRankGapSwap(
        assignments,
        lockedSeatKeys,
        draft.config.rankGapThreshold,
        rankMap,
      );
      if (next == null) {
        break;
      }
      assignments = next;
    }
    return draft.copyWith(assignments: assignments);
  }

  List<SeatingAssignment>? _bestRankGapSwap(
    List<SeatingAssignment> assignments,
    Set<String> lockedSeatKeys,
    int threshold,
    Map<String, int> rankMap,
  ) {
    final currentScore = _rankGapScore(assignments, threshold, rankMap);
    var bestScore = currentScore;
    List<SeatingAssignment>? bestAssignments;

    for (var i = 0; i < assignments.length; i++) {
      final firstKey = '${assignments[i].seat.row}-${assignments[i].seat.col}';
      if (lockedSeatKeys.contains(firstKey)) {
        continue;
      }
      for (var j = i + 1; j < assignments.length; j++) {
        final secondKey =
            '${assignments[j].seat.row}-${assignments[j].seat.col}';
        if (lockedSeatKeys.contains(secondKey)) {
          continue;
        }
        final swapped = assignments.toList();
        swapped[i] = SeatingAssignment(
          seat: assignments[i].seat,
          student: assignments[j].student,
        );
        swapped[j] = SeatingAssignment(
          seat: assignments[j].seat,
          student: assignments[i].student,
        );
        final score = _rankGapScore(swapped, threshold, rankMap);
        if (score > bestScore) {
          bestScore = score;
          bestAssignments = swapped;
        }
      }
    }
    return bestAssignments;
  }
}

class GroupBalanceOptimizer extends ConstraintOptimizer {
  const GroupBalanceOptimizer();

  @override
  ArrangeDraft optimize(ArrangeDraft draft) {
    if (draft.groups.length <= 1) {
      return draft;
    }
    final assignments = draft.assignments.toList();
    final seatToGroup = <String, String>{};
    for (final group in draft.groups) {
      for (final seat in group.seats) {
        seatToGroup['${seat.row}-${seat.col}'] = group.groupId;
      }
    }

    final lockedSeatKeys = draft.fixedSeatStudentMap.keys.toSet();
    final rankMap = _rankMap(assignments);
    var improved = true;
    while (improved) {
      improved = false;
      final averages = _groupAverages(assignments, seatToGroup);
      if (averages.length <= 1) {
        break;
      }
      final maxGroup =
          averages.entries.reduce((a, b) => a.value > b.value ? a : b).key;
      final minGroup =
          averages.entries.reduce((a, b) => a.value < b.value ? a : b).key;
      final maxAssignments = assignments.where(
        (assignment) =>
            seatToGroup['${assignment.seat.row}-${assignment.seat.col}'] ==
            maxGroup,
      );
      final minAssignments = assignments.where(
        (assignment) =>
            seatToGroup['${assignment.seat.row}-${assignment.seat.col}'] ==
            minGroup,
      );
      for (final high in maxAssignments) {
        for (final low in minAssignments) {
          final highKey = '${high.seat.row}-${high.seat.col}';
          final lowKey = '${low.seat.row}-${low.seat.col}';
          if (lockedSeatKeys.contains(highKey) ||
              lockedSeatKeys.contains(lowKey)) {
            continue;
          }
          final beforeSpread = _averageSpread(averages);
          final swapped = assignments.toList();
          final highIndex =
              swapped.indexWhere((item) => item.student.id == high.student.id);
          final lowIndex =
              swapped.indexWhere((item) => item.student.id == low.student.id);
          if (highIndex == -1 || lowIndex == -1) {
            continue;
          }
          swapped[highIndex] =
              SeatingAssignment(seat: high.seat, student: low.student);
          swapped[lowIndex] =
              SeatingAssignment(seat: low.seat, student: high.student);
          final afterSpread =
              _averageSpread(_groupAverages(swapped, seatToGroup));
          final beforeRankGapScore = _rankGapScore(
            assignments,
            draft.config.rankGapThreshold,
            rankMap,
          );
          final afterRankGapScore = _rankGapScore(
            swapped,
            draft.config.rankGapThreshold,
            rankMap,
          );
          if (afterSpread < beforeSpread &&
              afterRankGapScore >= beforeRankGapScore) {
            assignments
              ..clear()
              ..addAll(swapped);
            improved = true;
            break;
          }
        }
        if (improved) {
          break;
        }
      }
    }
    return draft.copyWith(assignments: assignments);
  }
}

class SpecialRuleOptimizer extends ConstraintOptimizer {
  const SpecialRuleOptimizer();

  @override
  ArrangeDraft optimize(ArrangeDraft draft) {
    if (draft.pairConstraints.isEmpty) {
      return draft;
    }

    final assignments = draft.assignments.toList();
    final lockedSeatKeys = draft.fixedSeatStudentMap.keys.toSet();
    final seatToGroup = _seatToGroup(draft.groups);
    final rankMap = _rankMap(assignments);
    var bestScore = _arrangementScore(
      assignments,
      draft,
      seatToGroup,
      rankMap,
    );
    for (var iteration = 0; iteration < 80; iteration++) {
      var improved = false;
      for (var i = 0; i < assignments.length; i++) {
        final firstKey =
            '${assignments[i].seat.row}-${assignments[i].seat.col}';
        if (lockedSeatKeys.contains(firstKey)) {
          continue;
        }
        for (var j = i + 1; j < assignments.length; j++) {
          final secondKey =
              '${assignments[j].seat.row}-${assignments[j].seat.col}';
          if (lockedSeatKeys.contains(secondKey)) {
            continue;
          }
          final swapped = assignments.toList();
          swapped[i] = SeatingAssignment(
              seat: assignments[i].seat, student: assignments[j].student);
          swapped[j] = SeatingAssignment(
              seat: assignments[j].seat, student: assignments[i].student);
          final score = _arrangementScore(
            swapped,
            draft,
            seatToGroup,
            rankMap,
          );
          if (score > bestScore) {
            assignments
              ..clear()
              ..addAll(swapped);
            bestScore = score;
            improved = true;
          }
        }
      }
      if (!improved) {
        break;
      }
    }
    return draft.copyWith(assignments: assignments);
  }
}

Map<String, String> _seatToGroup(List<SeatGroup> groups) {
  final result = <String, String>{};
  for (final group in groups) {
    for (final seat in group.seats) {
      result['${seat.row}-${seat.col}'] = group.groupId;
    }
  }
  return result;
}

List<(SeatingAssignment, SeatingAssignment)> _deskMateAssignmentPairs(
  List<SeatingAssignment> assignments,
) {
  final pairs = <(SeatingAssignment, SeatingAssignment)>[];
  for (var i = 0; i < assignments.length; i++) {
    for (var j = i + 1; j < assignments.length; j++) {
      if (_seatRelation(assignments[i].seat, assignments[j].seat) ==
          _SeatRelation.deskMate) {
        pairs.add((assignments[i], assignments[j]));
      }
    }
  }
  return pairs;
}

Map<String, double> _groupAverages(
  List<SeatingAssignment> assignments,
  Map<String, String> seatToGroup,
) {
  final sums = <String, double>{};
  final counts = <String, int>{};
  for (final assignment in assignments) {
    final groupId =
        seatToGroup['${assignment.seat.row}-${assignment.seat.col}'];
    if (groupId == null) {
      continue;
    }
    sums[groupId] = (sums[groupId] ?? 0) + _totalScore(assignment.student);
    counts[groupId] = (counts[groupId] ?? 0) + 1;
  }
  return {
    for (final entry in sums.entries)
      entry.key: entry.value / (counts[entry.key] ?? 1),
  };
}

double _averageSpread(Map<String, double> averages) {
  if (averages.isEmpty) {
    return 0;
  }
  final min = averages.values.reduce((a, b) => a < b ? a : b);
  final max = averages.values.reduce((a, b) => a > b ? a : b);
  return max - min;
}

double _arrangementScore(
  List<SeatingAssignment> assignments,
  ArrangeDraft draft,
  Map<String, String> seatToGroup,
  Map<String, int> rankMap,
) {
  final specialRuleScore =
      _constraintScore(assignments, draft.pairConstraints).toDouble();
  final rankGapScore = _rankGapScore(
    assignments,
    draft.config.rankGapThreshold,
    rankMap,
  );
  final groupBalanceScore = _groupBalanceScore(assignments, seatToGroup);

  return specialRuleScore * 1000000 + rankGapScore * 1000 + groupBalanceScore;
}

int _constraintScore(
  List<SeatingAssignment> assignments,
  List<StudentPairConstraint> constraints,
) {
  final byStudent = {for (final item in assignments) item.student.id: item};
  var score = 0;
  for (final constraint in constraints) {
    final first = byStudent[constraint.studentAId];
    final second = byStudent[constraint.studentBId];
    if (first == null || second == null) {
      score -= 100000;
      continue;
    }
    final relation = _seatRelation(first.seat, second.seat);
    final valid = _matchesConstraint(constraint.type, relation);
    score += valid ? 10000 : -20000;
    if (constraint.type == PairConstraintType.mustAdjacent && valid) {
      score += 5000;
    }
  }
  return score;
}

double _rankGapScore(
  List<SeatingAssignment> assignments,
  int rankGapThreshold,
  Map<String, int> rankMap,
) {
  var score = 0.0;
  for (final pair in _deskMateAssignmentPairs(assignments)) {
    final gap = (_rankValue(pair.$1.student, rankMap) -
            _rankValue(pair.$2.student, rankMap))
        .abs();
    if (gap > rankGapThreshold) {
      score -= (gap - rankGapThreshold) * 1000;
    }
  }
  return score;
}

double _groupBalanceScore(
  List<SeatingAssignment> assignments,
  Map<String, String> seatToGroup,
) {
  if (seatToGroup.isEmpty) {
    return 0;
  }
  return -_averageSpread(_groupAverages(assignments, seatToGroup));
}

bool _matchesConstraint(PairConstraintType type, _SeatRelation relation) {
  return switch (type) {
    PairConstraintType.mustAdjacent =>
      relation == _SeatRelation.deskMate || relation == _SeatRelation.frontBack,
    PairConstraintType.cannotAdjacent => relation == _SeatRelation.other,
    PairConstraintType.mustDeskMate => relation == _SeatRelation.deskMate,
    PairConstraintType.mustFrontBack => relation == _SeatRelation.frontBack,
    PairConstraintType.avoidDeskMate => relation != _SeatRelation.deskMate,
    PairConstraintType.avoidFrontBack => relation != _SeatRelation.frontBack,
  };
}

double _totalScore(Student student) {
  final scoreTotal =
      student.scores.fold<double>(0, (sum, score) => sum + score.score);
  if (scoreTotal > 0) {
    return scoreTotal;
  }
  if (student.rank != null && student.rank! > 0) {
    return 1000 - student.rank!.toDouble();
  }
  return 0;
}

Map<String, int> _rankMap(List<SeatingAssignment> assignments) {
  final sorted = assignments.toList()
    ..sort((a, b) {
      final rankA = a.student.rank ?? 1 << 20;
      final rankB = b.student.rank ?? 1 << 20;
      if (rankA != rankB) {
        return rankA.compareTo(rankB);
      }
      return _totalScore(b.student).compareTo(_totalScore(a.student));
    });
  return {
    for (var index = 0; index < sorted.length; index++)
      sorted[index].student.id: sorted[index].student.rank ?? index + 1,
  };
}

int _rankValue(Student student, Map<String, int> rankMap) {
  return student.rank ?? rankMap[student.id] ?? (1 << 20);
}

enum _SeatRelation { deskMate, frontBack, other }

_SeatRelation _seatRelation(SeatPosition a, SeatPosition b) {
  if (a.row == b.row && (a.col - b.col).abs() == 1) {
    return _SeatRelation.deskMate;
  }
  if (a.col == b.col && (a.row - b.row).abs() == 1) {
    return _SeatRelation.frontBack;
  }
  return _SeatRelation.other;
}
