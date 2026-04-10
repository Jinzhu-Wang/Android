import 'package:flutter/material.dart';

import '../../algorithm/seat_arranger.dart';
import '../../models/student_models.dart';

class AddConstraintDialog extends StatefulWidget {
  const AddConstraintDialog({super.key, required this.students});

  final List<Student> students;

  @override
  State<AddConstraintDialog> createState() => _AddConstraintDialogState();
}

class _AddConstraintDialogState extends State<AddConstraintDialog> {
  late String? studentAId;
  late String? studentBId;
  PairConstraintType type = PairConstraintType.mustDeskMate;

  @override
  void initState() {
    super.initState();
    studentAId = widget.students.first.id;
    studentBId = widget.students[1].id;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加特殊约束'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: studentAId,
            decoration: const InputDecoration(labelText: '学生甲'),
            items: widget.students
                .map(
                  (student) => DropdownMenuItem<String>(
                    value: student.id,
                    child: Text(student.name),
                  ),
                )
                .toList(),
            onChanged: (value) => setState(() => studentAId = value),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: studentBId,
            decoration: const InputDecoration(labelText: '学生乙'),
            items: widget.students
                .map(
                  (student) => DropdownMenuItem<String>(
                    value: student.id,
                    child: Text(student.name),
                  ),
                )
                .toList(),
            onChanged: (value) => setState(() => studentBId = value),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<PairConstraintType>(
            initialValue: type,
            decoration: const InputDecoration(labelText: '约束类型'),
            items: PairConstraintType.values
                .map(
                  (value) => DropdownMenuItem(
                    value: value,
                    child: Text(_constraintTypeLabel(value)),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) setState(() => type = value);
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            final firstId = studentAId;
            final secondId = studentBId;
            if (firstId == null || secondId == null) {
              Navigator.of(context).pop(null);
              return;
            }
            Navigator.of(context).pop(
              StudentPairConstraint(
                type: type,
                studentAId: firstId,
                studentBId: secondId,
              ),
            );
          },
          child: const Text('添加'),
        ),
      ],
    );
  }

  String _constraintTypeLabel(PairConstraintType type) {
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
