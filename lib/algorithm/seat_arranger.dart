import '../models/student_models.dart';

enum PairConstraintType {
  mustAdjacent,
  cannotAdjacent,
  mustDeskMate,
  mustFrontBack,
  avoidDeskMate,
  avoidFrontBack,
}

enum SeatRelation { deskMate, frontBack, other }

enum SeatZone { front, middle, back }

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
  static const _maxOptimizeIterations = 120;
  static const _mustScore = 240000;
  static const _avoidScore = 150000;
  static const _violationPenalty = 260000;
  static const _distanceFactor = 120;
  static const _countPenaltyFactor = 900;
  static const _zoneBalanceFactor = 1400;

  List<SeatingAssignment> arrange({
    required List<Student> students,
    required ClassroomLayout layout,
    Map<String, String> fixedSeatStudentMap = const {},
    List<StudentPairConstraint> pairConstraints = const [],
  }) {
    final rankedStudents = _rankStudents(students);
    final studentsById = {for (final s in rankedStudents) s.id: s};
    final seatMetas = _buildSeatMetas(layout);
    final seatMetaByKey = {for (final m in seatMetas) _seatKey(m.seat): m};
    final state = _ArrangementState();

    final fixedEntries = fixedSeatStudentMap.entries.toList()
      ..sort((a, b) => _compareSeatKey(a.key, b.key));
    for (final entry in fixedEntries) {
      final seat = _seatFromKey(entry.key);
      final student = studentsById[entry.value];
      if (seat == null || student == null) continue;
      final seatMeta = seatMetaByKey[_seatKey(seat)];
      if (seatMeta == null) continue;
      state.assign(student, seatMeta, locked: true);
    }

    final fixedStudentIds = fixedSeatStudentMap.values.toSet();
    final constraints = pairConstraints.map(_normalizeConstraint).toList()
      ..sort((a, b) {
        final priority = _constraintPriority(a, fixedStudentIds)
            .compareTo(_constraintPriority(b, fixedStudentIds));
        if (priority != 0) return priority;
        return a.constraint.studentAId.compareTo(b.constraint.studentAId);
      });

    _placeConstraintStudents(constraints, state, seatMetas, studentsById);

    final remaining = rankedStudents.where((s) => !state.hasStudent(s.id));
    _placeRemainingStudents(remaining, constraints, state, seatMetas);

    final result = state.assignments.toList();
    _optimizeArrangement(
      result,
      constraints,
      state.lockedSeatKeys,
      seatMetaByKey,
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

  void _placeConstraintStudents(
    List<_NormalizedConstraint> constraints,
    _ArrangementState state,
    List<_SeatMeta> seatMetas,
    Map<String, Student> studentsById,
  ) {
    for (final constraint in constraints) {
      final studentA = studentsById[constraint.constraint.studentAId];
      final studentB = studentsById[constraint.constraint.studentBId];
      if (studentA == null || studentB == null) continue;

      final aPlaced = state.hasStudent(studentA.id);
      final bPlaced = state.hasStudent(studentB.id);
      if (aPlaced && bPlaced) continue;

      if (aPlaced || bPlaced) {
        final anchor = aPlaced ? studentA : studentB;
        final floating = aPlaced ? studentB : studentA;
        final anchorSeat = state.seatOf(anchor.id);
        if (anchorSeat == null) continue;
        final bestSeat = _findBestSeatForAnchoredConstraint(
          floating,
          anchorSeat,
          constraint,
          state,
          seatMetas,
        );
        if (bestSeat != null) {
          state.assign(floating, bestSeat);
        }
        continue;
      }

      final pair = _findBestSeatPairForConstraint(
        studentA,
        studentB,
        constraint,
        state,
        seatMetas,
      );
      if (pair != null) {
        state.assign(studentA, pair.$1);
        state.assign(studentB, pair.$2);
      }
    }
  }

  void _placeRemainingStudents(
    Iterable<Student> students,
    List<_NormalizedConstraint> constraints,
    _ArrangementState state,
    List<_SeatMeta> seatMetas,
  ) {
    for (final student in students) {
      final available = state.availableSeats(seatMetas).toList();
      if (available.isEmpty) break;
      final targetZone =
          _pickTargetZone(state.assignments, available, seatMetas);
      available.sort(
        (a, b) => _scoreStandaloneSeat(
          student,
          a,
          targetZone,
          constraints,
          state,
          seatMetas,
        ).compareTo(
          _scoreStandaloneSeat(
            student,
            b,
            targetZone,
            constraints,
            state,
            seatMetas,
          ),
        ),
      );
      state.assign(student, available.last);
    }
  }

  _SeatMeta? _findBestSeatForAnchoredConstraint(
    Student floating,
    SeatPosition anchorSeat,
    _NormalizedConstraint constraint,
    _ArrangementState state,
    List<_SeatMeta> seatMetas,
  ) {
    _SeatMeta? best;
    var bestScore = -1 << 62;
    final available = state.availableSeats(seatMetas);
    for (final candidate in available) {
      final relation = _seatRelation(anchorSeat, candidate.seat);
      final score = _constraintRelationScore(
            constraint,
            relation,
            anchorSeat,
            candidate.seat,
          ) +
          _scoreStandaloneSeat(
            floating,
            candidate,
            candidate.zone,
            const [],
            state,
            seatMetas,
          );
      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }
    return best;
  }

  (_SeatMeta, _SeatMeta)? _findBestSeatPairForConstraint(
    Student studentA,
    Student studentB,
    _NormalizedConstraint constraint,
    _ArrangementState state,
    List<_SeatMeta> seatMetas,
  ) {
    final available = state.availableSeats(seatMetas).toList();
    (_SeatMeta, _SeatMeta)? best;
    var bestScore = -1 << 62;
    for (var i = 0; i < available.length; i++) {
      for (var j = i + 1; j < available.length; j++) {
        final seatA = available[i];
        final seatB = available[j];
        final relation = _seatRelation(seatA.seat, seatB.seat);
        final score = _constraintRelationScore(
              constraint,
              relation,
              seatA.seat,
              seatB.seat,
            ) +
            _scoreStandaloneSeat(
              studentA,
              seatA,
              seatA.zone,
              const [],
              state,
              seatMetas,
            ) +
            _scoreStandaloneSeat(
              studentB,
              seatB,
              seatB.zone,
              const [],
              state,
              seatMetas,
            );
        if (score > bestScore) {
          bestScore = score;
          best = (seatA, seatB);
        }
      }
    }
    return best;
  }

  int _scoreStandaloneSeat(
    Student student,
    _SeatMeta seatMeta,
    SeatZone targetZone,
    List<_NormalizedConstraint> constraints,
    _ArrangementState state,
    List<_SeatMeta> allSeats,
  ) {
    var score = 0;
    if (seatMeta.zone == targetZone) {
      score += 20000;
    }
    score -= seatMeta.zoneOrderIndex * 25;

    final strength = _studentStrength(student);
    final stats = _buildZoneStats(state.assignments, _seatMetaByKey(allSeats));
    final zoneAverage = stats[seatMeta.zone]?.averageStrength ?? 0;
    score -= (zoneAverage - strength).abs().round() * 20;

    for (final constraint in constraints) {
      final raw = constraint.constraint;
      final otherId = raw.studentAId == student.id
          ? raw.studentBId
          : raw.studentBId == student.id
              ? raw.studentAId
              : null;
      if (otherId == null) continue;
      final otherSeat = state.seatOf(otherId);
      if (otherSeat == null) continue;
      score += _constraintRelationScore(
        constraint,
        _seatRelation(seatMeta.seat, otherSeat),
        seatMeta.seat,
        otherSeat,
      );
    }
    return score;
  }

  SeatZone _pickTargetZone(
    List<SeatingAssignment> assignments,
    List<_SeatMeta> available,
    List<_SeatMeta> allSeats,
  ) {
    final stats = _buildZoneStats(assignments, _seatMetaByKey(allSeats));
    final capacity = _zoneCapacity(allSeats);
    final availableZones = available.map((s) => s.zone).toSet();
    var bestZone = SeatZone.middle;
    var bestScore = double.infinity;
    for (final zone in SeatZone.values) {
      if (!availableZones.contains(zone)) continue;
      final count = stats[zone]?.count ?? 0;
      final total = capacity[zone] ?? 1;
      final average = stats[zone]?.averageStrength ?? 0;
      final score = count / total + average / 100000;
      if (score < bestScore) {
        bestScore = score;
        bestZone = zone;
      }
    }
    return bestZone;
  }

  void _optimizeArrangement(
    List<SeatingAssignment> assignments,
    List<_NormalizedConstraint> constraints,
    Set<String> lockedSeatKeys,
    Map<String, _SeatMeta> seatMetaByKey,
  ) {
    var bestScore = _arrangementScore(assignments, constraints, seatMetaByKey);
    for (var iteration = 0; iteration < _maxOptimizeIterations; iteration++) {
      var improved = false;
      for (var i = 0; i < assignments.length; i++) {
        if (lockedSeatKeys.contains(_seatKey(assignments[i].seat))) continue;
        for (var j = i + 1; j < assignments.length; j++) {
          if (lockedSeatKeys.contains(_seatKey(assignments[j].seat))) continue;
          final swapped = assignments.toList();
          swapped[i] = assignments[i].copyWith(seat: assignments[j].seat);
          swapped[j] = assignments[j].copyWith(seat: assignments[i].seat);
          final score = _arrangementScore(swapped, constraints, seatMetaByKey);
          if (score > bestScore) {
            assignments
              ..clear()
              ..addAll(swapped);
            bestScore = score;
            improved = true;
          }
        }
      }
      if (!improved) break;
    }
    assignments
        .sort((a, b) => _compareSeatKey(_seatKey(a.seat), _seatKey(b.seat)));
  }

  int _arrangementScore(
    List<SeatingAssignment> assignments,
    List<_NormalizedConstraint> constraints,
    Map<String, _SeatMeta> seatMetaByKey,
  ) {
    final byStudent = {for (final a in assignments) a.student.id: a};
    var score = _zoneBalanceScore(assignments, seatMetaByKey);

    for (final constraint in constraints) {
      final seatA = byStudent[constraint.constraint.studentAId]?.seat;
      final seatB = byStudent[constraint.constraint.studentBId]?.seat;
      if (seatA == null || seatB == null) {
        score -= _violationPenalty;
        continue;
      }
      score += _constraintRelationScore(
        constraint,
        _seatRelation(seatA, seatB),
        seatA,
        seatB,
      );
    }

    return score;
  }

  int _zoneBalanceScore(
    List<SeatingAssignment> assignments,
    Map<String, _SeatMeta> seatMetaByKey,
  ) {
    final stats = _buildZoneStats(assignments, seatMetaByKey);
    if (stats.isEmpty) return 0;
    final averages = stats.values
        .where((s) => s.count > 0)
        .map((s) => s.averageStrength)
        .toList();
    if (averages.length <= 1) return 0;
    final minAverage = averages.reduce((a, b) => a < b ? a : b);
    final maxAverage = averages.reduce((a, b) => a > b ? a : b);
    final countSpread = stats.values.map((s) => s.count).reduce(
              (a, b) => a > b ? a : b,
            ) -
        stats.values.map((s) => s.count).reduce((a, b) => a < b ? a : b);
    return -((maxAverage - minAverage).abs() * _zoneBalanceFactor).round() -
        countSpread * _countPenaltyFactor;
  }

  int _constraintRelationScore(
    _NormalizedConstraint constraint,
    SeatRelation relation,
    SeatPosition seatA,
    SeatPosition seatB,
  ) {
    final distance =
        (seatA.row - seatB.row).abs() + (seatA.col - seatB.col).abs();
    final matches = constraint.matches(relation);
    switch (constraint.constraint.type) {
      case PairConstraintType.mustDeskMate:
      case PairConstraintType.mustFrontBack:
      case PairConstraintType.mustAdjacent:
        if (matches) {
          return _mustScore - distance * (_distanceFactor ~/ 3);
        }
        return -_violationPenalty - distance * _distanceFactor;
      case PairConstraintType.avoidDeskMate:
      case PairConstraintType.avoidFrontBack:
      case PairConstraintType.cannotAdjacent:
        if (matches) {
          return _avoidScore + distance * _distanceFactor;
        }
        return -_violationPenalty;
    }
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

  int _constraintPriority(
    _NormalizedConstraint constraint,
    Set<String> fixedStudentIds,
  ) {
    final involvesFixed =
        fixedStudentIds.contains(constraint.constraint.studentAId) ||
            fixedStudentIds.contains(constraint.constraint.studentBId);
    final fixedOffset = involvesFixed ? -100 : 0;
    final base = switch (constraint.constraint.type) {
      PairConstraintType.mustDeskMate => 0,
      PairConstraintType.mustFrontBack => 1,
      PairConstraintType.mustAdjacent => 2,
      PairConstraintType.avoidDeskMate => 3,
      PairConstraintType.avoidFrontBack => 4,
      PairConstraintType.cannotAdjacent => 5,
    };
    return fixedOffset + base;
  }

  List<_SeatMeta> _buildSeatMetas(ClassroomLayout layout) {
    final disabled = layout.disabledSeats.map(_seatKey).toSet();
    final rowsWithSeats = <int>{};
    final seats = <SeatPosition>[];
    for (var row = 0; row < layout.rows; row++) {
      for (var col = 0; col < layout.cols; col++) {
        final seat = SeatPosition(row: row, col: col);
        if (disabled.contains(_seatKey(seat))) continue;
        seats.add(seat);
        rowsWithSeats.add(row);
      }
    }

    final zoneByRow = _buildRowZoneMap(rowsWithSeats.toList()..sort());
    final metas = <_SeatMeta>[];
    for (final zone in SeatZone.values) {
      final zoneSeats = seats
          .where((seat) => zoneByRow[seat.row] == zone)
          .toList()
        ..sort((a, b) => _compareSeatKey(_seatKey(a), _seatKey(b)));
      final ordered = _interleaveSeats(zoneSeats);
      for (var index = 0; index < ordered.length; index++) {
        metas.add(
          _SeatMeta(
            seat: ordered[index],
            zone: zone,
            zoneOrderIndex: index,
          ),
        );
      }
    }
    return metas;
  }

  Map<int, SeatZone> _buildRowZoneMap(List<int> rows) {
    if (rows.isEmpty) return {};
    final base = rows.length ~/ 3;
    final remainder = rows.length % 3;
    final frontCount = base + (remainder > 0 ? 1 : 0);
    final middleCount = base + (remainder > 1 ? 1 : 0);
    final result = <int, SeatZone>{};
    for (var index = 0; index < rows.length; index++) {
      final zone = index < frontCount
          ? SeatZone.front
          : index < frontCount + middleCount
              ? SeatZone.middle
              : SeatZone.back;
      result[rows[index]] = zone;
    }
    return result;
  }

  List<SeatPosition> _interleaveSeats(List<SeatPosition> seats) {
    final result = <SeatPosition>[];
    var left = 0;
    var right = seats.length - 1;
    while (left <= right) {
      result.add(seats[left]);
      if (left != right) {
        result.add(seats[right]);
      }
      left++;
      right--;
    }
    return result;
  }

  Map<SeatZone, int> _zoneCapacity(List<_SeatMeta> seats) {
    final capacity = {for (final zone in SeatZone.values) zone: 0};
    for (final seat in seats) {
      capacity[seat.zone] = (capacity[seat.zone] ?? 0) + 1;
    }
    return capacity;
  }

  Map<SeatZone, _ZoneStats> _buildZoneStats(
    List<SeatingAssignment> assignments,
    Map<String, _SeatMeta> seatMetaByKey,
  ) {
    final stats = <SeatZone, _ZoneStats>{};
    for (final assignment in assignments) {
      final meta = seatMetaByKey[_seatKey(assignment.seat)];
      if (meta == null) continue;
      final current = stats[meta.zone] ?? _ZoneStats.empty();
      stats[meta.zone] = current.add(_studentStrength(assignment.student));
    }
    return stats;
  }

  Map<String, _SeatMeta> _seatMetaByKey(List<_SeatMeta> seats) {
    return {for (final seat in seats) _seatKey(seat.seat): seat};
  }

  double _studentStrength(Student student) {
    final rank = student.rank;
    if (rank != null && rank > 0) {
      return 1000 - rank.toDouble();
    }
    final scoreSum = student.scores.where((score) {
      final subject = score.subject.toLowerCase().trim();
      return subject != 'total' && subject != 'total score';
    }).fold<double>(0, (sum, score) => sum + score.score);
    if (scoreSum > 0) return scoreSum;
    return student.averageScore;
  }

  List<Student> _rankStudents(List<Student> students) {
    final sorted = students.toList()
      ..sort((a, b) {
        final rankA = a.rank;
        final rankB = b.rank;
        if (rankA != null && rankB != null && rankA != rankB) {
          return rankA.compareTo(rankB);
        }
        return _studentStrength(b).compareTo(_studentStrength(a));
      });
    return sorted;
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

class _SeatMeta {
  const _SeatMeta({
    required this.seat,
    required this.zone,
    required this.zoneOrderIndex,
  });

  final SeatPosition seat;
  final SeatZone zone;
  final int zoneOrderIndex;
}

class _ZoneStats {
  const _ZoneStats({
    required this.count,
    required this.strengthSum,
  });

  factory _ZoneStats.empty() {
    return const _ZoneStats(count: 0, strengthSum: 0);
  }

  final int count;
  final double strengthSum;

  double get averageStrength => count == 0 ? 0 : strengthSum / count;

  _ZoneStats add(double strength) {
    return _ZoneStats(count: count + 1, strengthSum: strengthSum + strength);
  }
}

class _ArrangementState {
  final Map<String, SeatingAssignment> _byStudentId = {};
  final Map<String, SeatingAssignment> _bySeatKey = {};
  final Set<String> lockedSeatKeys = <String>{};

  List<SeatingAssignment> get assignments => _byStudentId.values.toList();

  bool hasStudent(String studentId) => _byStudentId.containsKey(studentId);

  SeatPosition? seatOf(String studentId) => _byStudentId[studentId]?.seat;

  bool assign(Student student, _SeatMeta seatMeta, {bool locked = false}) {
    final seatKey = '${seatMeta.seat.row}-${seatMeta.seat.col}';
    if (_byStudentId.containsKey(student.id) ||
        _bySeatKey.containsKey(seatKey)) {
      return false;
    }
    final assignment = SeatingAssignment(seat: seatMeta.seat, student: student);
    _byStudentId[student.id] = assignment;
    _bySeatKey[seatKey] = assignment;
    if (locked) lockedSeatKeys.add(seatKey);
    return true;
  }

  Iterable<_SeatMeta> availableSeats(List<_SeatMeta> seatMetas) sync* {
    for (final seatMeta in seatMetas) {
      final seatKey = '${seatMeta.seat.row}-${seatMeta.seat.col}';
      if (!_bySeatKey.containsKey(seatKey)) {
        yield seatMeta;
      }
    }
  }
}

extension _SeatingAssignmentCopy on SeatingAssignment {
  SeatingAssignment copyWith({SeatPosition? seat, Student? student}) {
    return SeatingAssignment(
      seat: seat ?? this.seat,
      student: student ?? this.student,
    );
  }
}
