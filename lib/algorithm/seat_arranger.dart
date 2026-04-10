import '../models/student_models.dart';
import 'constraints/constraint_optimizer.dart';
import 'core/arrange_models.dart';
import 'core/constraint_models.dart';
import 'grouping/grouping_mode.dart';
import 'grouping/no_grouping_mode.dart';
import 'grouping/user_defined_grouping_mode.dart';
import 'pairing/leader_helper_strategy.dart';
import 'pairing/pairing_strategy.dart';
import 'pairing/subject_complement_strategy.dart';

export 'core/arrange_models.dart'
    show
        ArrangeConfig,
        ArrangeResult,
        GroupingModeType,
        PairingStrategyType,
        SeatGroup;
export 'core/constraint_models.dart'
    show PairConstraintType, StudentPairConstraint;

enum SeatRelation { deskMate, frontBack, other }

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
  List<SeatingAssignment> arrange({
    required List<Student> students,
    required ClassroomLayout layout,
    Map<String, String> fixedSeatStudentMap = const {},
    List<StudentPairConstraint> pairConstraints = const [],
    ArrangeConfig config = const ArrangeConfig(),
  }) {
    return arrangeResult(
      students: students,
      layout: layout,
      fixedSeatStudentMap: fixedSeatStudentMap,
      pairConstraints: pairConstraints,
      config: config,
    ).assignments;
  }

  ArrangeResult arrangeResult({
    required List<Student> students,
    required ClassroomLayout layout,
    Map<String, String> fixedSeatStudentMap = const {},
    List<StudentPairConstraint> pairConstraints = const [],
    ArrangeConfig config = const ArrangeConfig(),
  }) {
    final studentsById = {for (final student in students) student.id: student};
    final fixedAssignments = _buildFixedAssignments(
      fixedSeatStudentMap,
      studentsById,
      layout,
    );
    final fixedStudentIds =
        fixedAssignments.map((assignment) => assignment.student.id).toSet();
    final availableSeats = _buildAvailableSeats(layout);
    final groupingMode = _createGroupingMode(config.groupingMode);
    final groups = groupingMode.buildGroups(
      students: students,
      seats: availableSeats,
      config: config,
    );

    final studentProfiles = _buildStudentProfiles(
      students
          .where((student) => !fixedStudentIds.contains(student.id))
          .toList(),
    );
    final pairingStrategy = _createPairingStrategy(config.pairingStrategy);
    var draft = pairingStrategy.arrange(
      students: studentProfiles,
      groups: groups,
      lockedAssignments: fixedAssignments,
      config: config,
      fixedSeatStudentMap: fixedSeatStudentMap,
      pairConstraints: pairConstraints,
    );

    final optimizers = <ConstraintOptimizer>[
      const FixedSeatOptimizer(),
      const GroupBalanceOptimizer(),
      const ScoreGapOptimizer(),
      const SpecialRuleOptimizer(),
    ];
    for (final optimizer in optimizers) {
      draft = optimizer.optimize(draft);
    }

    final assignments = draft.assignments.toList()
      ..sort((a, b) => _compareSeatKey(_seatKey(a.seat), _seatKey(b.seat)));
    return ArrangeResult(
      assignments: assignments,
      groups: draft.groups,
      deskMatePairs: _buildDeskMatePairs(assignments),
    );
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
    final bySeat = {for (final a in assignments) _seatKey(a.seat): a};
    final byStudent = {for (final a in assignments) a.student.id: a};
    final fixedStatuses = <FixedSeatStatus>[];
    final pairStatuses = <PairConstraintStatus>[];
    final messages = <String>[];

    for (final entry in fixedSeatStudentMap.entries) {
      final actualStudentId = bySeat[entry.key]?.student.id;
      final satisfied = actualStudentId == entry.value;
      fixedStatuses.add(
        FixedSeatStatus(
          seatKey: entry.key,
          expectedStudentId: entry.value,
          actualStudentId: actualStudentId,
          isSatisfied: satisfied,
        ),
      );
      if (!satisfied) {
        messages.add(
          '固定座位冲突：学生 ${entry.value} 不在座位 ${entry.key}。',
        );
      }
    }

    for (final raw in pairConstraints) {
      final constraint = _normalizeConstraint(raw);
      final aSeat = byStudent[raw.studentAId]?.seat;
      final bSeat = byStudent[raw.studentBId]?.seat;
      final relation =
          aSeat == null || bSeat == null ? null : _seatRelation(aSeat, bSeat);
      final satisfied = relation != null && constraint.matches(relation);
      pairStatuses.add(
        PairConstraintStatus(
          constraint: raw,
          studentASeat: aSeat,
          studentBSeat: bSeat,
          relation: relation,
          isSatisfied: satisfied,
        ),
      );
      if (!satisfied) {
        messages.add(_constraintMessage(raw, relation));
      }
    }

    return RuleCheckResult(
      allSatisfied: messages.isEmpty,
      unmetMessages: messages,
      fixedSeatStatuses: fixedStatuses,
      pairConstraintStatuses: pairStatuses,
    );
  }

  _NormalizedConstraint _normalizeConstraint(StudentPairConstraint constraint) {
    switch (constraint.type) {
      case PairConstraintType.mustAdjacent:
        return _NormalizedConstraint(
          constraint: constraint,
          acceptedRelations: const {
            SeatRelation.deskMate,
            SeatRelation.frontBack
          },
          rejectedRelations: const {},
        );
      case PairConstraintType.cannotAdjacent:
        return _NormalizedConstraint(
          constraint: constraint,
          acceptedRelations: const {SeatRelation.other},
          rejectedRelations: const {
            SeatRelation.deskMate,
            SeatRelation.frontBack
          },
        );
      case PairConstraintType.mustDeskMate:
        return _NormalizedConstraint(
          constraint: constraint,
          acceptedRelations: const {SeatRelation.deskMate},
          rejectedRelations: const {},
        );
      case PairConstraintType.mustFrontBack:
        return _NormalizedConstraint(
          constraint: constraint,
          acceptedRelations: const {SeatRelation.frontBack},
          rejectedRelations: const {},
        );
      case PairConstraintType.avoidDeskMate:
        return _NormalizedConstraint(
          constraint: constraint,
          acceptedRelations: const {SeatRelation.frontBack, SeatRelation.other},
          rejectedRelations: const {SeatRelation.deskMate},
        );
      case PairConstraintType.avoidFrontBack:
        return _NormalizedConstraint(
          constraint: constraint,
          acceptedRelations: const {SeatRelation.deskMate, SeatRelation.other},
          rejectedRelations: const {SeatRelation.frontBack},
        );
    }
  }

  List<StudentProfile> _buildStudentProfiles(List<Student> students) {
    final sorted = students.toList()
      ..sort((a, b) => _totalScore(b).compareTo(_totalScore(a)));
    final result = <StudentProfile>[];
    for (var index = 0; index < sorted.length; index++) {
      final student = sorted[index];
      final chineseScore = _subjectScore(student, const ['语文', '语文成绩']);
      final mathScore = _subjectScore(student, const ['数学', '数学成绩']);
      final englishScore =
          _subjectScore(student, const ['外语', '英语', '英文', '英语成绩']);
      final strengths = <StudentSubject, double>{
        StudentSubject.chinese: chineseScore,
        StudentSubject.math: mathScore,
        StudentSubject.english: englishScore,
      };
      final strongest =
          strengths.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
      final weakest =
          strengths.entries.reduce((a, b) => a.value <= b.value ? a : b).key;
      final strengthLevel = index < (sorted.length / 3).ceil()
          ? StudentStrengthLevel.strong
          : index >= sorted.length - (sorted.length / 3).floor()
              ? StudentStrengthLevel.weak
              : StudentStrengthLevel.middle;
      result.add(
        StudentProfile(
          student: student,
          rankValue: student.rank ?? index + 1,
          totalScore: _totalScore(student),
          chineseScore: chineseScore,
          mathScore: mathScore,
          englishScore: englishScore,
          strongestSubject: strongest,
          weakestSubject: weakest,
          strengthLevel: strengthLevel,
        ),
      );
    }
    return result;
  }

  List<SeatingAssignment> _buildFixedAssignments(
    Map<String, String> fixedSeatStudentMap,
    Map<String, Student> studentsById,
    ClassroomLayout layout,
  ) {
    final disabledSeatKeys = layout.disabledSeats.map(_seatKey).toSet();
    final assignments = <SeatingAssignment>[];
    final assignedStudentIds = <String>{};
    final fixedEntries = fixedSeatStudentMap.entries.toList()
      ..sort((a, b) => _compareSeatKey(a.key, b.key));
    for (final entry in fixedEntries) {
      final seat = _seatFromKey(entry.key);
      final student = studentsById[entry.value];
      if (seat == null || student == null) {
        continue;
      }
      if (disabledSeatKeys.contains(entry.key)) {
        continue;
      }
      if (!assignedStudentIds.add(student.id)) {
        continue;
      }
      assignments.add(SeatingAssignment(seat: seat, student: student));
    }
    return assignments;
  }

  List<SeatPosition> _buildAvailableSeats(ClassroomLayout layout) {
    final disabledSeatKeys = layout.disabledSeats.map(_seatKey).toSet();
    final seats = <SeatPosition>[];
    for (var row = 0; row < layout.rows; row++) {
      for (var col = 0; col < layout.cols; col++) {
        final seat = SeatPosition(row: row, col: col);
        if (!disabledSeatKeys.contains(_seatKey(seat))) {
          seats.add(seat);
        }
      }
    }
    return seats;
  }

  GroupingMode _createGroupingMode(GroupingModeType type) {
    return switch (type) {
      GroupingModeType.noGrouping => const NoGroupingMode(),
      GroupingModeType.userDefinedGroup => const UserDefinedGroupingMode(),
    };
  }

  PairingStrategy _createPairingStrategy(PairingStrategyType type) {
    return switch (type) {
      PairingStrategyType.leaderHelper => const LeaderHelperStrategy(),
      PairingStrategyType.subjectComplement =>
        const SubjectComplementStrategy(),
    };
  }

  List<DeskMatePair> _buildDeskMatePairs(List<SeatingAssignment> assignments) {
    final result = <DeskMatePair>[];
    for (var i = 0; i < assignments.length; i++) {
      for (var j = i + 1; j < assignments.length; j++) {
        if (_seatRelation(assignments[i].seat, assignments[j].seat) ==
            SeatRelation.deskMate) {
          result.add(
            DeskMatePair(
              studentAId: assignments[i].student.id,
              studentBId: assignments[j].student.id,
            ),
          );
        }
      }
    }
    return result;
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

  double _subjectScore(Student student, List<String> aliases) {
    for (final alias in aliases) {
      for (final score in student.scores) {
        if (score.subject.trim() == alias) {
          return score.score;
        }
      }
    }
    return 0;
  }

  SeatPosition? _seatFromKey(String key) {
    final parts = key.split('-');
    if (parts.length != 2) return null;
    final row = int.tryParse(parts[0]);
    final col = int.tryParse(parts[1]);
    if (row == null || col == null) return null;
    return SeatPosition(row: row, col: col);
  }

  int _compareSeatKey(String a, String b) {
    final seatA = _seatFromKey(a);
    final seatB = _seatFromKey(b);
    if (seatA == null || seatB == null) return a.compareTo(b);
    final rowCompare = seatA.row.compareTo(seatB.row);
    if (rowCompare != 0) return rowCompare;
    return seatA.col.compareTo(seatB.col);
  }

  SeatRelation _seatRelation(SeatPosition a, SeatPosition b) {
    final sameRow = a.row == b.row;
    final sameCol = a.col == b.col;
    if (sameRow && (a.col - b.col).abs() == 1) {
      return SeatRelation.deskMate;
    }
    if (sameCol && (a.row - b.row).abs() == 1) {
      return SeatRelation.frontBack;
    }
    return SeatRelation.other;
  }

  String _constraintMessage(
    StudentPairConstraint constraint,
    SeatRelation? actualRelation,
  ) {
    final relationText = switch (actualRelation) {
      SeatRelation.deskMate => '同桌',
      SeatRelation.frontBack => '前后排',
      SeatRelation.other => '不相邻',
      null => '未全部安排座位',
    };
    final expectedText = switch (constraint.type) {
      PairConstraintType.mustAdjacent => '必须相邻（同桌或前后）',
      PairConstraintType.cannotAdjacent => '不能相邻（不同桌也不前后）',
      PairConstraintType.mustDeskMate => '必须同桌',
      PairConstraintType.mustFrontBack => '必须前后排',
      PairConstraintType.avoidDeskMate => '避免同桌',
      PairConstraintType.avoidFrontBack => '避免前后排',
    };
    return '特殊约束未满足：${constraint.studentAId} 和 '
        '${constraint.studentBId} 需要“$expectedText”，实际为“$relationText”。';
  }

  String _seatKey(SeatPosition seat) => '${seat.row}-${seat.col}';
}

class _NormalizedConstraint {
  const _NormalizedConstraint({
    required this.constraint,
    required this.acceptedRelations,
    required this.rejectedRelations,
  });

  final StudentPairConstraint constraint;
  final Set<SeatRelation> acceptedRelations;
  final Set<SeatRelation> rejectedRelations;

  bool matches(SeatRelation relation) {
    if (rejectedRelations.contains(relation)) return false;
    return acceptedRelations.contains(relation);
  }
}
