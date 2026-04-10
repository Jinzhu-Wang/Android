import 'package:flutter/material.dart';

import '../../models/student_models.dart';

class FixedSeatDialog extends StatelessWidget {
  const FixedSeatDialog({
    super.key,
    required this.row,
    required this.col,
    required this.currentId,
    required this.availableStudents,
  });

  final int row;
  final int col;
  final String? currentId;
  final List<Student> availableStudents;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('固定座位（第 ${row + 1} 行，第 ${col + 1} 列）'),
      content: SizedBox(
        width: 360,
        height: 360,
        child: Column(
          children: [
            ListTile(
              leading: Icon(
                currentId == null ? Icons.check_circle : Icons.circle_outlined,
                color: currentId == null ? Colors.orange : null,
              ),
              title: const Text('清除固定座位'),
              onTap: () => Navigator.of(context).pop(''),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                itemCount: availableStudents.length,
                itemBuilder: (context, index) {
                  final student = availableStudents[index];
                  final selected = currentId == student.id;
                  return ListTile(
                    leading: Icon(
                      selected ? Icons.check_circle : Icons.circle_outlined,
                      color: selected ? Colors.orange : null,
                    ),
                    title: Text(student.name),
                    onTap: () => Navigator.of(context).pop(student.id),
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
          child: const Text('取消'),
        ),
      ],
    );
  }
}
