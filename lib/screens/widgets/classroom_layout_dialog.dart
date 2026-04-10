import 'package:flutter/material.dart';

class ClassroomLayoutDialog extends StatefulWidget {
  const ClassroomLayoutDialog({
    super.key,
    required this.initialRows,
    required this.initialCols,
  });

  final int initialRows;
  final int initialCols;

  @override
  State<ClassroomLayoutDialog> createState() => _ClassroomLayoutDialogState();
}

class _ClassroomLayoutDialogState extends State<ClassroomLayoutDialog> {
  late final TextEditingController rowController;
  late final TextEditingController colController;

  @override
  void initState() {
    super.initState();
    rowController = TextEditingController(text: widget.initialRows.toString());
    colController = TextEditingController(text: widget.initialCols.toString());
  }

  @override
  void dispose() {
    rowController.dispose();
    colController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('教室布局'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: rowController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '行数'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: colController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '列数'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            ClassroomLayoutDialogResult(
              rowsText: rowController.text,
              colsText: colController.text,
            ),
          ),
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class ClassroomLayoutDialogResult {
  const ClassroomLayoutDialogResult({
    required this.rowsText,
    required this.colsText,
  });

  final String rowsText;
  final String colsText;
}
