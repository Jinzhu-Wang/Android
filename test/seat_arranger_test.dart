import 'package:flutter_seat_planner/algorithm/seat_arranger.dart';
import 'package:flutter_seat_planner/algorithm/core/student_score_utils.dart';
import 'package:flutter_seat_planner/models/student_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('studentTotalScore', () {
    test('prefers explicit total score when present', () {
      const student = Student(
        id: 's1',
        name: 'Student 1',
        scores: [
          SubjectScore(subject: '总分', score: 150),
          SubjectScore(subject: '语文', score: 100),
          SubjectScore(subject: '数学', score: 100),
        ],
      );

      expect(studentTotalScore(student), 150);
    });

    test('falls back to subject sum and then rank score', () {
      const subjectOnly = Student(
        id: 's2',
        name: 'Student 2',
        scores: [
          SubjectScore(subject: '语文', score: 80),
          SubjectScore(subject: '数学', score: 90),
        ],
      );
      const rankOnly = Student(
        id: 's3',
        name: 'Student 3',
        scores: [],
        rank: 12,
      );

      expect(studentTotalScore(subjectOnly), 170);
      expect(studentTotalScore(rankOnly), 988);
    });
  });

  group('SeatArranger', () {
    test('keeps fixed seats locked during arrangement and optimization', () {
      final students = _students(6);
      final arranger = SeatArranger();

      final result = arranger.arrange(
        students: students,
        layout: const ClassroomLayout(rows: 3, cols: 2),
        fixedSeatStudentMap: {'0-0': students[4].id},
        pairConstraints: [
          StudentPairConstraint(
            type: PairConstraintType.mustDeskMate,
            studentAId: students[0].id,
            studentBId: students[1].id,
          ),
        ],
      );

      final fixedSeat = _seatOf(result, students[4].id);
      expect(fixedSeat.row, 0);
      expect(fixedSeat.col, 0);
    });

    test('does not assign one student to multiple fixed seats', () {
      final students = _students(4);
      final arranger = SeatArranger();

      final result = arranger.arrange(
        students: students,
        layout: const ClassroomLayout(rows: 2, cols: 2),
        fixedSeatStudentMap: {
          '0-0': students[0].id,
          '0-1': students[0].id,
        },
      );

      final assignedStudentIds =
          result.map((assignment) => assignment.student.id).toList();
      expect(assignedStudentIds.toSet(), hasLength(assignedStudentIds.length));
      final fixedSeat = _seatOf(result, students[0].id);
      expect(fixedSeat.row, 0);
      expect(fixedSeat.col, 0);
    });

    test('leader helper prefers the largest allowed rank gap', () {
      final students = _students(8);
      final arranger = SeatArranger();

      final result = arranger.arrange(
        students: students,
        layout: const ClassroomLayout(rows: 4, cols: 2),
        config: const ArrangeConfig(rankGapThreshold: 4),
      );

      final leaderSeat = _seatOf(result, students[0].id);
      final expectedMateSeat = _seatOf(result, students[4].id);
      expect(_relation(leaderSeat, expectedMateSeat), SeatRelation.deskMate);
    });

    test('rank gap threshold applies without special constraints', () {
      final students = _students(30);
      final arranger = SeatArranger();

      final result = arranger.arrange(
        students: students,
        layout: const ClassroomLayout(rows: 15, cols: 2),
        config: const ArrangeConfig(rankGapThreshold: 15),
      );

      expect(_maxDeskMateRankGap(result), lessThanOrEqualTo(15));
    });

    test('distinguishes desk-mate and front-back constraints', () {
      final students = _students(6);
      final arranger = SeatArranger();

      final deskMateResult = arranger.arrange(
        students: students,
        layout: const ClassroomLayout(rows: 3, cols: 2),
        pairConstraints: [
          StudentPairConstraint(
            type: PairConstraintType.mustDeskMate,
            studentAId: students[0].id,
            studentBId: students[1].id,
          ),
        ],
      );

      expect(
        _relation(
          _seatOf(deskMateResult, students[0].id),
          _seatOf(deskMateResult, students[1].id),
        ),
        SeatRelation.deskMate,
      );

      final frontBackResult = arranger.arrange(
        students: students,
        layout: const ClassroomLayout(rows: 3, cols: 2),
        pairConstraints: [
          StudentPairConstraint(
            type: PairConstraintType.mustFrontBack,
            studentAId: students[0].id,
            studentBId: students[1].id,
          ),
        ],
      );

      expect(
        _relation(
          _seatOf(frontBackResult, students[0].id),
          _seatOf(frontBackResult, students[1].id),
        ),
        SeatRelation.frontBack,
      );
    });

    test('keeps legacy cannotAdjacent as neither desk-mate nor front-back', () {
      final students = _students(6);
      final arranger = SeatArranger();

      final result = arranger.arrange(
        students: students,
        layout: const ClassroomLayout(rows: 3, cols: 2),
        pairConstraints: [
          StudentPairConstraint(
            type: PairConstraintType.cannotAdjacent,
            studentAId: students[0].id,
            studentBId: students[1].id,
          ),
        ],
      );

      expect(
        _relation(
            _seatOf(result, students[0].id), _seatOf(result, students[1].id)),
        SeatRelation.other,
      );
    });

    test('returns diagnostics for impossible fixed relationship constraints',
        () {
      final students = _students(4);
      final arranger = SeatArranger();
      final constraints = [
        StudentPairConstraint(
          type: PairConstraintType.mustDeskMate,
          studentAId: students[0].id,
          studentBId: students[1].id,
        ),
      ];

      final result = arranger.arrange(
        students: students,
        layout: const ClassroomLayout(rows: 2, cols: 2),
        fixedSeatStudentMap: {
          '0-0': students[0].id,
          '1-0': students[1].id,
        },
        pairConstraints: constraints,
      );
      final check = arranger.checkRules(
        assignments: result,
        fixedSeatStudentMap: {
          '0-0': students[0].id,
          '1-0': students[1].id,
        },
        pairConstraints: constraints,
      );

      expect(check.allSatisfied, isFalse);
      expect(check.unmetMessages, isNotEmpty);
      expect(check.fixedSeatStatuses.every((status) => status.isSatisfied),
          isTrue);
    });

    test('detects conflicting pair constraints before arranging', () {
      final students = _students(4);
      final arranger = SeatArranger();

      final validation = arranger.validateBeforeArrange(
        students: students,
        layout: const ClassroomLayout(rows: 2, cols: 2),
        pairConstraints: [
          StudentPairConstraint(
            type: PairConstraintType.mustDeskMate,
            studentAId: students[0].id,
            studentBId: students[1].id,
          ),
          StudentPairConstraint(
            type: PairConstraintType.avoidDeskMate,
            studentAId: students[1].id,
            studentBId: students[0].id,
          ),
        ],
      );

      expect(validation.canArrange, isFalse);
      expect(validation.messages, isNotEmpty);
    });

    test('detects fixed seats that make pair constraints impossible', () {
      final students = _students(4);
      final arranger = SeatArranger();

      final validation = arranger.validateBeforeArrange(
        students: students,
        layout: const ClassroomLayout(rows: 2, cols: 2),
        fixedSeatStudentMap: {
          '0-0': students[0].id,
          '1-1': students[1].id,
        },
        pairConstraints: [
          StudentPairConstraint(
            type: PairConstraintType.mustDeskMate,
            studentAId: students[0].id,
            studentBId: students[1].id,
          ),
        ],
      );

      expect(validation.canArrange, isFalse);
      expect(validation.messages, isNotEmpty);
    });

    test('returns arrange result with desk-mate pairs and groups', () {
      final students = _students(6);
      final arranger = SeatArranger();

      final result = arranger.arrangeResult(
        students: students,
        layout: const ClassroomLayout(rows: 3, cols: 2),
      );

      expect(result.assignments, isNotEmpty);
      expect(result.groups, hasLength(1));
      expect(result.groups.first.groupId, 'all');
      expect(result.deskMatePairs, isNotEmpty);
      expect(result.studentToSeat.length, result.assignments.length);
    });

    test('supports user defined groups in arrange result', () {
      final students = _students(4);
      final arranger = SeatArranger();

      final result = arranger.arrangeResult(
        students: students,
        layout: const ClassroomLayout(rows: 2, cols: 2),
        config: const ArrangeConfig(
          groupingMode: GroupingModeType.userDefinedGroup,
          userDefinedGroups: [
            SeatGroup(
              groupId: 'g1',
              seats: [
                SeatPosition(row: 0, col: 0),
                SeatPosition(row: 0, col: 1),
              ],
            ),
            SeatGroup(
              groupId: 'g2',
              seats: [
                SeatPosition(row: 1, col: 0),
                SeatPosition(row: 1, col: 1),
              ],
            ),
          ],
        ),
      );

      expect(result.groups, hasLength(2));
      expect(result.groups.map((group) => group.groupId),
          containsAll(['g1', 'g2']));
    });

    test('supports subject complement pairing strategy', () {
      final students = _subjectComplementStudents();
      final arranger = SeatArranger();

      final result = arranger.arrange(
        students: students,
        layout: const ClassroomLayout(rows: 2, cols: 2),
        config: const ArrangeConfig(
          pairingStrategy: PairingStrategyType.subjectComplement,
        ),
      );

      expect(result, hasLength(4));
      expect(_countDeskMatePairs(result), greaterThanOrEqualTo(1));
    });

    test('subject complement respects rank gap in user defined groups', () {
      final students = _subjectComplementStudentsByRank(50);
      final arranger = SeatArranger();

      final result = arranger.arrange(
        students: students,
        layout: const ClassroomLayout(rows: 25, cols: 2),
        config: ArrangeConfig(
          groupingMode: GroupingModeType.userDefinedGroup,
          pairingStrategy: PairingStrategyType.subjectComplement,
          rankGapThreshold: 10,
          userDefinedGroups: [
            for (var groupIndex = 0; groupIndex < 5; groupIndex++)
              SeatGroup(
                groupId: 'g$groupIndex',
                seats: [
                  for (var row = groupIndex * 5;
                      row < groupIndex * 5 + 5;
                      row++)
                    SeatPosition(row: row, col: 0),
                  for (var row = groupIndex * 5;
                      row < groupIndex * 5 + 5;
                      row++)
                    SeatPosition(row: row, col: 1),
                ],
              ),
          ],
        ),
      );

      expect(_maxDeskMateRankGap(result), lessThanOrEqualTo(10));
    });

    test('keeps teacher assigned single seats out of desk-mate pairs', () {
      final students = _subjectComplementStudentsByRank(51);
      final arranger = SeatArranger();
      const fixedSeatMap = {
        '0-0': 'subject-1',
        '0-3': 'subject-25',
        '0-6': 'subject-51',
      };

      final result = arranger.arrange(
        students: students,
        layout: _realisticLayout(),
        fixedSeatStudentMap: fixedSeatMap,
        config: ArrangeConfig(
          groupingMode: GroupingModeType.userDefinedGroup,
          pairingStrategy: PairingStrategyType.subjectComplement,
          rankGapThreshold: 10,
          userDefinedGroups: _realisticFourSeatGroups(),
        ),
      );

      expect(result, hasLength(51));
      expect(_seatOf(result, 'subject-1'), _matchesSeat(0, 0));
      expect(_seatOf(result, 'subject-25'), _matchesSeat(0, 3));
      expect(_seatOf(result, 'subject-51'), _matchesSeat(0, 6));
      expect(_studentIdsWithoutDeskMate(result),
          containsAll(['subject-1', 'subject-25', 'subject-51']));
      expect(_maxDeskMateRankGap(result), lessThanOrEqualTo(10));
    });
  });
}

List<Student> _students(int count) {
  return List.generate(
    count,
    (index) => Student(
      id: 's$index',
      name: 'Student $index',
      rank: index + 1,
      scores: [
        SubjectScore(subject: 'Chinese', score: 90 - index.toDouble()),
        SubjectScore(subject: 'Math', score: 92 - index.toDouble()),
        SubjectScore(subject: 'English', score: 88 - index.toDouble()),
      ],
    ),
  );
}

List<Student> _subjectComplementStudents() {
  return const [
    Student(
      id: 'a',
      name: '学生A',
      scores: [
        SubjectScore(subject: '语文', score: 78),
        SubjectScore(subject: '数学', score: 98),
        SubjectScore(subject: '英语', score: 70),
      ],
      rank: 1,
    ),
    Student(
      id: 'b',
      name: '学生B',
      scores: [
        SubjectScore(subject: '语文', score: 72),
        SubjectScore(subject: '数学', score: 68),
        SubjectScore(subject: '英语', score: 97),
      ],
      rank: 2,
    ),
    Student(
      id: 'c',
      name: '学生C',
      scores: [
        SubjectScore(subject: '语文', score: 95),
        SubjectScore(subject: '数学', score: 74),
        SubjectScore(subject: '英语', score: 73),
      ],
      rank: 3,
    ),
    Student(
      id: 'd',
      name: '学生D',
      scores: [
        SubjectScore(subject: '语文', score: 69),
        SubjectScore(subject: '数学', score: 84),
        SubjectScore(subject: '英语', score: 88),
      ],
      rank: 4,
    ),
  ];
}

List<Student> _subjectComplementStudentsByRank(int count) {
  return List.generate(count, (index) {
    final rank = index + 1;
    final subjectPattern = index % 3;
    final strongScore = 100 - rank * 0.1;
    final regularScore = 72 - rank * 0.1;
    return Student(
      id: 'subject-$rank',
      name: '学生$rank',
      rank: rank,
      scores: [
        SubjectScore(
            subject: '语文',
            score: subjectPattern == 0 ? strongScore : regularScore),
        SubjectScore(
            subject: '数学',
            score: subjectPattern == 1 ? strongScore : regularScore),
        SubjectScore(
            subject: '英语',
            score: subjectPattern == 2 ? strongScore : regularScore),
      ],
    );
  });
}

ClassroomLayout _realisticLayout() {
  final disabled = {
    '0-1',
    '0-2',
    '0-4',
    '0-5',
    '0-7',
    '0-8',
    for (var row = 1; row <= 5; row++) ...{
      '$row-2',
      '$row-5',
      '$row-8',
    },
    '6-2',
    '6-5',
    '6-8',
    '6-9',
    '6-10',
  };
  return ClassroomLayout(
    rows: 7,
    cols: 11,
    disabledSeats: [
      for (final key in disabled)
        SeatPosition(
          row: int.parse(key.split('-')[0]),
          col: int.parse(key.split('-')[1]),
        ),
    ],
  );
}

List<SeatGroup> _realisticFourSeatGroups() {
  const columnGroups = [
    [0, 1],
    [3, 4],
    [6, 7],
    [9, 10],
  ];
  final layout = _realisticLayout();
  final disabled =
      layout.disabledSeats.map((seat) => '${seat.row}-${seat.col}').toSet();
  final groups = <SeatGroup>[];
  var groupIndex = 1;
  for (final cols in columnGroups) {
    final deskRows = <int>[];
    for (var row = 0; row < layout.rows; row++) {
      final hasFullDesk = cols.every((col) => !disabled.contains('$row-$col'));
      if (hasFullDesk) {
        deskRows.add(row);
      }
    }
    for (var index = 0; index < deskRows.length; index += 2) {
      if (index + 1 >= deskRows.length) break;
      groups.add(
        SeatGroup(
          groupId: 'g$groupIndex',
          seats: [
            for (final row in [deskRows[index], deskRows[index + 1]])
              for (final col in cols) SeatPosition(row: row, col: col),
          ],
        ),
      );
      groupIndex++;
    }
  }
  return groups;
}

SeatPosition _seatOf(List<SeatingAssignment> assignments, String studentId) {
  return assignments.firstWhere((a) => a.student.id == studentId).seat;
}

Matcher _matchesSeat(int row, int col) {
  return isA<SeatPosition>()
      .having((seat) => seat.row, 'row', row)
      .having((seat) => seat.col, 'col', col);
}

SeatRelation _relation(SeatPosition a, SeatPosition b) {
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

int _countDeskMatePairs(List<SeatingAssignment> assignments) {
  var count = 0;
  for (var i = 0; i < assignments.length; i++) {
    for (var j = i + 1; j < assignments.length; j++) {
      if (_relation(assignments[i].seat, assignments[j].seat) ==
          SeatRelation.deskMate) {
        count++;
      }
    }
  }
  return count;
}

int _maxDeskMateRankGap(List<SeatingAssignment> assignments) {
  var maxGap = 0;
  for (var i = 0; i < assignments.length; i++) {
    for (var j = i + 1; j < assignments.length; j++) {
      if (_relation(assignments[i].seat, assignments[j].seat) !=
          SeatRelation.deskMate) {
        continue;
      }
      final firstRank = assignments[i].student.rank;
      final secondRank = assignments[j].student.rank;
      if (firstRank == null || secondRank == null) {
        continue;
      }
      final gap = (firstRank - secondRank).abs();
      if (gap > maxGap) {
        maxGap = gap;
      }
    }
  }
  return maxGap;
}

Set<String> _studentIdsWithoutDeskMate(List<SeatingAssignment> assignments) {
  final result = <String>{};
  for (final assignment in assignments) {
    final hasDeskMate = assignments.any(
      (candidate) =>
          candidate.student.id != assignment.student.id &&
          _relation(assignment.seat, candidate.seat) == SeatRelation.deskMate,
    );
    if (!hasDeskMate) {
      result.add(assignment.student.id);
    }
  }
  return result;
}
