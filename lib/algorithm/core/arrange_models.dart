import '../../models/student_models.dart';
import 'constraint_models.dart';

enum GroupingModeType { noGrouping, userDefinedGroup }

enum PairingStrategyType { leaderHelper, subjectComplement }

enum StudentSubject { chinese, math, english, balanced }

enum StudentStrengthLevel { strong, middle, weak }

class SeatGroup {
  const SeatGroup({
    required this.groupId,
    required this.seats,
  });

  final String groupId;
  final List<SeatPosition> seats;
}

class ArrangeConfig {
  const ArrangeConfig({
    this.groupingMode = GroupingModeType.noGrouping,
    this.pairingStrategy = PairingStrategyType.leaderHelper,
    this.rankGapThreshold = 15,
    this.userDefinedGroups = const [],
  });

  final GroupingModeType groupingMode;
  final PairingStrategyType pairingStrategy;
  final int rankGapThreshold;
  final List<SeatGroup> userDefinedGroups;
}

class StudentProfile {
  const StudentProfile({
    required this.student,
    required this.rankValue,
    required this.totalScore,
    required this.chineseScore,
    required this.mathScore,
    required this.englishScore,
    required this.strongestSubject,
    required this.weakestSubject,
    required this.strengthLevel,
  });

  final Student student;
  final int rankValue;
  final double totalScore;
  final double chineseScore;
  final double mathScore;
  final double englishScore;
  final StudentSubject strongestSubject;
  final StudentSubject weakestSubject;
  final StudentStrengthLevel strengthLevel;
}

class DeskMatePair {
  const DeskMatePair({
    required this.studentAId,
    required this.studentBId,
  });

  final String studentAId;
  final String studentBId;
}

class ArrangeDraft {
  ArrangeDraft({
    required this.assignments,
    required this.groups,
    required this.fixedSeatStudentMap,
    required this.pairConstraints,
    required this.config,
  });

  final List<SeatingAssignment> assignments;
  final List<SeatGroup> groups;
  final Map<String, String> fixedSeatStudentMap;
  final List<StudentPairConstraint> pairConstraints;
  final ArrangeConfig config;

  ArrangeDraft copyWith({
    List<SeatingAssignment>? assignments,
    List<SeatGroup>? groups,
  }) {
    return ArrangeDraft(
      assignments: assignments ?? this.assignments,
      groups: groups ?? this.groups,
      fixedSeatStudentMap: fixedSeatStudentMap,
      pairConstraints: pairConstraints,
      config: config,
    );
  }
}

class ArrangeResult {
  const ArrangeResult({
    required this.assignments,
    required this.groups,
    required this.deskMatePairs,
  });

  final List<SeatingAssignment> assignments;
  final List<SeatGroup> groups;
  final List<DeskMatePair> deskMatePairs;

  Map<String, SeatPosition> get studentToSeat => {
        for (final assignment in assignments)
          assignment.student.id: assignment.seat,
      };
}
