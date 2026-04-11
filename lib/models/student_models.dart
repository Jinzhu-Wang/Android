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

class FixedSeatAssignment {
  const FixedSeatAssignment({
    required this.seat,
    required this.studentId,
  });

  final SeatPosition seat;
  final String studentId;
}

class FixedSeatAssignments {
  FixedSeatAssignments([Map<String, String>? initialSeatKeyMap])
      : _bySeatKey = initialSeatKeyMap == null
            ? <String, String>{}
            : Map<String, String>.from(initialSeatKeyMap);

  final Map<String, String> _bySeatKey;

  int get length => _bySeatKey.length;

  Iterable<String> get seatKeys => _bySeatKey.keys;

  Iterable<MapEntry<String, String>> get seatKeyEntries => _bySeatKey.entries;

  Iterable<FixedSeatAssignment> get assignments sync* {
    for (final entry in _bySeatKey.entries) {
      final parts = entry.key.split('-');
      if (parts.length != 2) continue;
      final row = int.tryParse(parts[0]);
      final col = int.tryParse(parts[1]);
      if (row == null || col == null) continue;
      yield FixedSeatAssignment(
        seat: SeatPosition(row: row, col: col),
        studentId: entry.value,
      );
    }
  }

  bool containsSeat(SeatPosition seat) =>
      _bySeatKey.containsKey(_seatKey(seat));

  String? studentIdAt(SeatPosition seat) => _bySeatKey[_seatKey(seat)];

  void assign(SeatPosition seat, String studentId) {
    _bySeatKey[_seatKey(seat)] = studentId;
  }

  void removeSeat(SeatPosition seat) {
    _bySeatKey.remove(_seatKey(seat));
  }

  void removeStudent(String studentId) {
    _bySeatKey.removeWhere((_, value) => value == studentId);
  }

  void clear() {
    _bySeatKey.clear();
  }

  Map<String, String> toSeatKeyMap() => Map<String, String>.from(_bySeatKey);

  FixedSeatAssignments copy() => FixedSeatAssignments(_bySeatKey);

  void replaceWith(FixedSeatAssignments other) {
    _bySeatKey
      ..clear()
      ..addAll(other._bySeatKey);
  }

  static String _seatKey(SeatPosition seat) => '${seat.row}-${seat.col}';
}
