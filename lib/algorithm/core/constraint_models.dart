enum PairConstraintType {
  mustAdjacent,
  cannotAdjacent,
  mustDeskMate,
  mustFrontBack,
  avoidDeskMate,
  avoidFrontBack,
}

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
