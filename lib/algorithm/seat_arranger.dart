import '../models/student_models.dart';
import 'constraints/constraint_optimizer.dart';
import 'core/arrange_models.dart';
import 'core/constraint_models.dart';
import 'core/seat_utils.dart';
import 'core/student_score_utils.dart';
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
export 'core/seat_utils.dart' show SeatRelation;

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

class PreArrangeValidationResult {
  const PreArrangeValidationResult({required this.messages});

  final List<String> messages;

  bool get canArrange => messages.isEmpty;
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
      ..sort((a, b) => compareSeatKey(seatKey(a.seat), seatKey(b.seat)));
    return ArrangeResult(
      assignments: assignments,
      groups: draft.groups,
      deskMatePairs: _buildDeskMatePairs(assignments),
    );
  }

  PreArrangeValidationResult validateBeforeArrange({
    required List<Student> students,
    required ClassroomLayout layout,
    Map<String, String> fixedSeatStudentMap = const {},
    List<StudentPairConstraint> pairConstraints = const [],
  }) {
    final messages = <String>[];
    final studentsById = {for (final student in students) student.id: student};
    final disabledSeatKeys = layout.disabledSeats.map(seatKey).toSet();
    final fixedStudentToSeat = <String, SeatPosition>{};

    for (final entry in fixedSeatStudentMap.entries) {
      final seat = seatFromKey(entry.key);
      final student = studentsById[entry.value];
      if (seat == null) {
        messages.add('固定座位配置无效：座位 ${entry.key} 不是有效坐标。');
        continue;
      }
      if (seat.row < 0 ||
          seat.row >= layout.rows ||
          seat.col < 0 ||
          seat.col >= layout.cols) {
        messages.add('固定座位配置无效：座位 ${entry.key} 超出当前教室布局。');
        continue;
      }
      if (disabledSeatKeys.contains(entry.key)) {
        messages.add('固定座位配置无效：座位 ${entry.key} 已被标记为不可用。');
        continue;
      }
      if (student == null) {
        messages.add('固定座位配置无效：学生 ${entry.value} 不在当前名单中。');
        continue;
      }
      final previousSeat = fixedStudentToSeat[student.id];
      if (previousSeat != null) {
        messages.add(
          '固定座位配置冲突：${student.name} 同时被固定到 '
          '${seatKey(previousSeat)} 和 ${entry.key}。',
        );
        continue;
      }
      fixedStudentToSeat[student.id] = seat;
    }

    final relationCandidatesByPair = <String, Set<SeatRelation>>{};
    for (final constraint in pairConstraints) {
      final first = studentsById[constraint.studentAId];
      final second = studentsById[constraint.studentBId];
      if (constraint.studentAId == constraint.studentBId) {
        messages.add('特殊约束配置无效：同一名学生不能和自己设置关系。');
        continue;
      }
      if (first == null || second == null) {
        messages.add(
          '特殊约束配置无效：${constraint.studentAId} 和 '
          '${constraint.studentBId} 未全部出现在当前名单中。',
        );
        continue;
      }

      final allowedRelations = _normalizeConstraint(
        constraint,
      ).acceptedRelations;
      final pairKey = _constraintPairKey(constraint);
      final currentCandidates = relationCandidatesByPair.putIfAbsent(
        pairKey,
        () => const {
          SeatRelation.deskMate,
          SeatRelation.frontBack,
          SeatRelation.other,
        }.toSet(),
      );
      currentCandidates.removeWhere(
        (relation) => !allowedRelations.contains(relation),
      );
      if (currentCandidates.isEmpty) {
        messages.add(
          '特殊约束配置冲突：${first.name} 和 ${second.name} 的多条关系规则互相矛盾。',
        );
        continue;
      }

      final firstSeat = fixedStudentToSeat[first.id];
      final secondSeat = fixedStudentToSeat[second.id];
      if (firstSeat != null && secondSeat != null) {
        final relation = seatRelation(firstSeat, secondSeat);
        final normalized = _normalizeConstraint(constraint);
        if (!normalized.matches(relation)) {
          messages.add(
            '特殊约束配置冲突：${first.name} 和 ${second.name} 已被固定在'
            '“${_relationText(relation)}”，但规则要求'
            '“${_constraintExpectedText(constraint.type)}”。',
          );
        }
      }
    }

    return PreArrangeValidationResult(messages: messages);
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
    final bySeat = {for (final a in assignments) seatKey(a.seat): a};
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
          aSeat == null || bSeat == null ? null : seatRelation(aSeat, bSeat);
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

  String _constraintPairKey(StudentPairConstraint constraint) {
    final ids = [constraint.studentAId, constraint.studentBId]..sort();
    return ids.join('|');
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
      ..sort((a, b) => studentTotalScore(b).compareTo(studentTotalScore(a)));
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
          totalScore: studentTotalScore(student),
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
    final disabledSeatKeys = layout.disabledSeats.map(seatKey).toSet();
    final assignments = <SeatingAssignment>[];
    final assignedStudentIds = <String>{};
    final fixedEntries = fixedSeatStudentMap.entries.toList()
      ..sort((a, b) => compareSeatKey(a.key, b.key));
    for (final entry in fixedEntries) {
      final seat = seatFromKey(entry.key);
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
    final disabledSeatKeys = layout.disabledSeats.map(seatKey).toSet();
    final seats = <SeatPosition>[];
    for (var row = 0; row < layout.rows; row++) {
      for (var col = 0; col < layout.cols; col++) {
        final seat = SeatPosition(row: row, col: col);
        if (!disabledSeatKeys.contains(seatKey(seat))) {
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
    for (final pair in deskMateAssignmentPairs(assignments)) {
      result.add(
        DeskMatePair(
          studentAId: pair.$1.student.id,
          studentBId: pair.$2.student.id,
        ),
      );
    }
    return result;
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

  String _constraintMessage(
    StudentPairConstraint constraint,
    SeatRelation? actualRelation,
  ) {
    final relationText =
        actualRelation == null ? '未全部安排座位' : _relationText(actualRelation);
    final expectedText = _constraintExpectedText(constraint.type);
    return '特殊约束未满足：${constraint.studentAId} 和 '
        '${constraint.studentBId} 需要“$expectedText”，实际为“$relationText”。';
  }

  String _relationText(SeatRelation relation) {
    return switch (relation) {
      SeatRelation.deskMate => '同桌',
      SeatRelation.frontBack => '前后排',
      SeatRelation.other => '不相邻',
    };
  }

  String _constraintExpectedText(PairConstraintType type) {
    return switch (type) {
      PairConstraintType.mustAdjacent => '必须相邻（同桌或前后）',
      PairConstraintType.cannotAdjacent => '不能相邻（不同桌也不前后）',
      PairConstraintType.mustDeskMate => '必须同桌',
      PairConstraintType.mustFrontBack => '必须前后排',
      PairConstraintType.avoidDeskMate => '避免同桌',
      PairConstraintType.avoidFrontBack => '避免前后排',
    };
  }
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
