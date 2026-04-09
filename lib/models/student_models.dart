class SubjectScore {
  const SubjectScore({required this.subject, required this.score});
  final String subject;
  final double score;
}

class Student {
  const Student({
    required this.id,
    required this.name,
    required this.scores,
    this.rank,
  });

  final String id;
  final String name;
  final List<SubjectScore> scores;
  final int? rank;

  double get averageScore {
    if (scores.isEmpty) return 0;
    final sum = scores.fold<double>(0, (value, e) => value + e.score);
    return sum / scores.length;
  }

  Student copyWith({
    String? id,
    String? name,
    List<SubjectScore>? scores,
    int? rank,
    bool clearRank = false,
  }) {
    return Student(
      id: id ?? this.id,
      name: name ?? this.name,
      scores: scores ?? this.scores,
      rank: clearRank ? null : (rank ?? this.rank),
    );
  }
}

class SeatPosition {
  const SeatPosition({required this.row, required this.col});
  final int row;
  final int col;
}

class SeatingAssignment {
  const SeatingAssignment({required this.seat, required this.student});
  final SeatPosition seat;
  final Student student;
}

class ClassroomLayout {
  const ClassroomLayout({
    required this.rows,
    required this.cols,
    this.disabledSeats = const <SeatPosition>[],
  });

  final int rows;
  final int cols;
  final List<SeatPosition> disabledSeats;
}
