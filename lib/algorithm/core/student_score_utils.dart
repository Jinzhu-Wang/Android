import '../../models/student_models.dart';

double studentTotalScore(Student student) {
  for (final score in student.scores) {
    if (score.subject.trim() == '总分') {
      return score.score;
    }
  }

  final subjectTotal = student.scores
      .where((score) => score.subject.trim() != '总分')
      .fold<double>(0, (sum, score) => sum + score.score);
  if (subjectTotal > 0) {
    return subjectTotal;
  }

  if (student.rank != null && student.rank! > 0) {
    return 1000 - student.rank!.toDouble();
  }
  return 0;
}
