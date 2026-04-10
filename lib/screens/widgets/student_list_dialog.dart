import 'package:flutter/material.dart';

import '../../models/student_models.dart';

class StudentListDialog extends StatelessWidget {
  const StudentListDialog({super.key, required this.students});

  final List<Student> students;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('学生列表'),
      content: SizedBox(
        width: 520,
        height: 420,
        child: students.isEmpty
            ? const Center(child: Text('暂未导入学生数据。'))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '姓名 / 排名 / 总分 / 语文 / 数学 / 外语',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.black54,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.separated(
                      itemCount: students.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final student = students[index];
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(_studentSummary(student)),
                        );
                      },
                    ),
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }

  String _studentSummary(Student student) {
    final rankText = student.rank == null ? '-' : student.rank.toString();
    final totalText = _scoreText(student, const ['总分', '总成绩', '总计']);
    final chineseText = _scoreText(student, const ['语文', '语文成绩']);
    final mathText = _scoreText(student, const ['数学', '数学成绩']);
    final englishText =
        _scoreText(student, const ['外语', '英语', '英文', '英语成绩']);
    return '${student.name} / 排名：$rankText / 总分：$totalText / 语文：$chineseText / 数学：$mathText / 外语：$englishText';
  }

  String _scoreText(Student student, List<String> aliases) {
    for (final alias in aliases) {
      for (final score in student.scores) {
        if (score.subject.trim() == alias) {
          return score.score.toStringAsFixed(1);
        }
      }
    }
    return '-';
  }
}
