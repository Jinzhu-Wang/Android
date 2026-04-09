import '../models/student_models.dart';

enum PairConstraintType { mustAdjacent, cannotAdjacent }

enum SeatRelation { deskMate, frontBack, other }

class StudentPairConstraint {
  const StudentPairConstraint({
    required this.type,
    required this.studentAId,
    required this.studentBId,
  });

  final PairConstraintType type;
  final String studentAId;
  final String studentBId;
}

class RuleCheckResult {
  const RuleCheckResult({
    required this.allSatisfied,
    required this.unmetMessages,
    this.fixedSeatStatuses = const [],
    this.pairConstraintStatuses = const [],
  });

  final bool allSatisfied;
  final List<String> unmetMessages;
  final List<FixedSeatStatus> fixedSeatStatuses;
  final List<PairConstraintStatus> pairConstraintStatuses;
}

class FixedSeatStatus {
  const FixedSeatStatus({
    required this.seatKey,
    required this.expectedStudentId,
    required this.actualStudentId,
    required this.isSatisfied,
  });

  final String seatKey;
  final String expectedStudentId;
  final String? actualStudentId;
  final bool isSatisfied;
}

class PairConstraintStatus {
  const PairConstraintStatus({
    required this.constraint,
    required this.studentASeat,
    required this.studentBSeat,
    required this.relation,
    required this.isSatisfied,
  });

  final StudentPairConstraint constraint;
  final SeatPosition? studentASeat;
  final SeatPosition? studentBSeat;
  final SeatRelation? relation;
  final bool isSatisfied;
}

class SeatArranger {
  static const _maxOptimizeIterations = 100;
  static const _deskMateBonusScore = 3000;
  static const _frontBackBonusScore = 2000;
  static const _baseProximityScore = 1000;
  static const _distancePenaltyPerUnit = 10;
  static const _deskMatePenaltyScore = -5000;
  static const _frontBackAvoidanceScore = 500;
  static const _otherConstraintBonusScore = 1000;

  List<SeatingAssignment> arrange({
    required List<Student> students,
    required ClassroomLayout layout,
    Map<String, String> fixedSeatStudentMap = const {},
    List<StudentPairConstraint> pairConstraints = const [],
  }) {
    final availableSeats = _buildSnakeSeats(layout);
    final arrangedStudents = _buildInterleavedStudents(_rankStudents(students));
    final studentsById = {for (final s in arrangedStudents) s.id: s};
    final remainingSeats = [...availableSeats];
    final remainingStudents = [...arrangedStudents];
    final lockedSeatKeys = <String>{};

    final result = <SeatingAssignment>[];
    for (final entry in fixedSeatStudentMap.entries) {
      final seat = _seatFromKey(entry.key);
      if (seat == null) continue;
      final seatExists =
          remainingSeats.any((s) => s.row == seat.row && s.col == seat.col);
      if (!seatExists) continue;
      final student = studentsById[entry.value];
      if (student == null) continue;
      result.add(SeatingAssignment(seat: seat, student: student));
      lockedSeatKeys.add(_seatKey(seat));
      remainingSeats.removeWhere((s) => s.row == seat.row && s.col == seat.col);
      remainingStudents.removeWhere((s) => s.id == student.id);
    }

    final count = remainingSeats.length < remainingStudents.length
        ? remainingSeats.length
        : remainingStudents.length;
    for (var i = 0; i < count; i++) {
      result.add(SeatingAssignment(
          seat: remainingSeats[i], student: remainingStudents[i]));
    }

    _optimizeForConstraints(
      assignments: result,
      constraints: pairConstraints,
      lockedSeatKeys: lockedSeatKeys,
    );

    return result;
  }

  bool allRulesSatisfied({
    required List<SeatingAssignment> assignments,
    Map<String, String> fixedSeatStudentMap = const {},
    List<StudentPairConstraint> pairConstraints = const [],
  }) {
    return checkRules(
      assignments: assignments,
      fixedSeatStudentMap: fixedSeatStudentMap,
      pairConstraints: pairConstraints,
    ).allSatisfied;
  }

  RuleCheckResult checkRules({
    required List<SeatingAssignment> assignments,
    Map<String, String> fixedSeatStudentMap = const {},
    List<StudentPairConstraint> pairConstraints = const [],
  }) {
    final unmet = <String>[];
    final fixedStatuses = <FixedSeatStatus>[];
    final pairStatuses = <PairConstraintStatus>[];

    final bySeat = {
      for (final a in assignments) _seatKey(a.seat): a.student.id
    };
    for (final fixed in fixedSeatStudentMap.entries) {
      final actualStudentId = bySeat[fixed.key];
      final isSatisfied = actualStudentId == fixed.value;
      fixedStatuses.add(
        FixedSeatStatus(
          seatKey: fixed.key,
          expectedStudentId: fixed.value,
          actualStudentId: actualStudentId,
          isSatisfied: isSatisfied,
        ),
      );
      if (!isSatisfied) {
        unmet.add('固定位置未满足：${fixed.key}');
      }
    }

    final byStudent = {for (final a in assignments) a.student.id: a.seat};
    for (final c in pairConstraints) {
      final sa = byStudent[c.studentAId];
      final sb = byStudent[c.studentBId];
      if (sa == null || sb == null) {
        pairStatuses.add(
          PairConstraintStatus(
            constraint: c,
            studentASeat: sa,
            studentBSeat: sb,
            relation: null,
            isSatisfied: false,
          ),
        );
        unmet.add('特殊需求未满足：指定学生未成功安排');
        continue;
      }

      final relation = _seatRelation(sa, sb);
      final isSatisfied = _isConstraintSatisfied(c, relation);
      pairStatuses.add(
        PairConstraintStatus(
          constraint: c,
          studentASeat: sa,
          studentBSeat: sb,
          relation: relation,
          isSatisfied: isSatisfied,
        ),
      );

      if (!isSatisfied) {
        if (c.type == PairConstraintType.mustAdjacent) {
          unmet.add('必须相邻未满足：${c.studentAId} - ${c.studentBId}');
        } else {
          unmet.add('不能相邻未满足：${c.studentAId} - ${c.studentBId}');
        }
      }
    }

    return RuleCheckResult(
      allSatisfied: unmet.isEmpty,
      unmetMessages: unmet,
      fixedSeatStatuses: fixedStatuses,
      pairConstraintStatuses: pairStatuses,
    );
  }

  SeatPosition? _seatFromKey(String key) {
    final parts = key.split('-');
    if (parts.length != 2) return null;
    final row = int.tryParse(parts[0]);
    final col = int.tryParse(parts[1]);
    if (row == null || col == null) return null;
    return SeatPosition(row: row, col: col);
  }

  SeatRelation _seatRelation(SeatPosition a, SeatPosition b) {
    final sameDeskPair =
        a.row == b.row && a.col != b.col && (a.col ~/ 2) == (b.col ~/ 2);
    if (sameDeskPair) {
      return SeatRelation.deskMate;
    }
    if (a.col == b.col && (a.row - b.row).abs() == 1) {
      return SeatRelation.frontBack;
    }
    return SeatRelation.other;
  }

  bool _isConstraintSatisfied(
      StudentPairConstraint constraint, SeatRelation relation) {
    if (constraint.type == PairConstraintType.mustAdjacent) {
      return relation == SeatRelation.deskMate ||
          relation == SeatRelation.frontBack;
    }
    return relation != SeatRelation.deskMate &&
        relation != SeatRelation.frontBack;
  }

  String _seatKey(SeatPosition seat) => '${seat.row}-${seat.col}';

  void _optimizeForConstraints({
    required List<SeatingAssignment> assignments,
    required List<StudentPairConstraint> constraints,
    required Set<String> lockedSeatKeys,
  }) {
    if (constraints.isEmpty || assignments.length < 2) return;
    var currentScore = _constraintScore(assignments, constraints);
    var improved = true;
    var iterations = 0;
    while (improved && iterations < _maxOptimizeIterations) {
      improved = false;
      iterations++;
      for (var i = 0; i < assignments.length; i++) {
        if (lockedSeatKeys.contains(_seatKey(assignments[i].seat))) continue;
        for (var j = i + 1; j < assignments.length; j++) {
          if (lockedSeatKeys.contains(_seatKey(assignments[j].seat))) continue;

          final si = assignments[i].student;
          final sj = assignments[j].student;
          assignments[i] = assignments[i].copyWithStudent(sj);
          assignments[j] = assignments[j].copyWithStudent(si);

          final nextScore = _constraintScore(assignments, constraints);
          if (nextScore > currentScore) {
            currentScore = nextScore;
            improved = true;
          } else {
            assignments[i] = assignments[i].copyWithStudent(si);
            assignments[j] = assignments[j].copyWithStudent(sj);
          }
        }
      }
    }
  }

  int _constraintScore(
    List<SeatingAssignment> assignments,
    List<StudentPairConstraint> constraints,
  ) {
    final byStudent = {for (final a in assignments) a.student.id: a.seat};
    var score = 0;
    for (final c in constraints) {
      final sa = byStudent[c.studentAId];
      final sb = byStudent[c.studentBId];
      if (sa == null || sb == null) continue;
      final relation = _seatRelation(sa, sb);
      final distance = (sa.row - sb.row).abs() + (sa.col - sb.col).abs();
      if (c.type == PairConstraintType.mustAdjacent) {
        if (relation == SeatRelation.deskMate) {
          score += _deskMateBonusScore;
        } else if (relation == SeatRelation.frontBack) {
          score += _frontBackBonusScore;
        } else {
          score += _baseProximityScore - distance * _distancePenaltyPerUnit;
        }
      } else {
        if (relation == SeatRelation.deskMate) {
          score += _deskMatePenaltyScore;
        } else if (relation == SeatRelation.frontBack) {
          score += _frontBackAvoidanceScore;
        } else {
          score += _otherConstraintBonusScore;
        }
      }
    }
    return score;
  }

  List<SeatPosition> _buildSnakeSeats(ClassroomLayout layout) {
    final seats = <SeatPosition>[];
    for (var r = 0; r < layout.rows; r++) {
      final rowSeats = <SeatPosition>[];
      for (var c = 0; c < layout.cols; c++) {
        final disabled =
            layout.disabledSeats.any((e) => e.row == r && e.col == c);
        if (!disabled) rowSeats.add(SeatPosition(row: r, col: c));
      }
      if (r.isOdd) {
        seats.addAll(rowSeats.reversed);
      } else {
        seats.addAll(rowSeats);
      }
    }
    return seats;
  }

  List<Student> _buildInterleavedStudents(List<Student> ranked) {
    if (ranked.length <= 2) return ranked;
    final result = <Student>[];
    var left = 0;
    var right = ranked.length - 1;
    while (left <= right) {
      result.add(ranked[left]);
      if (left != right) result.add(ranked[right]);
      left++;
      right--;
    }
    return result;
  }

  List<Student> _rankStudents(List<Student> students) {
    final allHaveRank =
        students.isNotEmpty && students.every((e) => e.rank != null);
    if (allHaveRank) {
      final ranked = [...students]..sort((a, b) => a.rank!.compareTo(b.rank!));
      return ranked;
    }

    final ranked = [...students]..sort((a, b) {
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

extension on SeatingAssignment {
  SeatingAssignment copyWithStudent(Student student) {
    return SeatingAssignment(seat: seat, student: student);
  }
}
