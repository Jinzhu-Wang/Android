import 'package:flutter/material.dart';

import '../../algorithm/core/seat_utils.dart';
import '../../models/student_models.dart';

enum SeatMarkType { fixed, special, warning }

class LegendBox extends StatelessWidget {
  const LegendBox({super.key, required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            color: color,
            border: Border.all(color: Colors.black12),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(width: 6),
        Text(label),
      ],
    );
  }
}

class DiagnosticChip extends StatelessWidget {
  const DiagnosticChip({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Chip(
      label: Text('$label：$value'),
      visualDensity: VisualDensity.compact,
      backgroundColor: Colors.white,
      side: const BorderSide(color: Colors.black12),
    );
  }
}

class DiagnosticSection extends StatelessWidget {
  const DiagnosticSection({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          ...children,
        ],
      ),
    );
  }
}

class SeatGrid extends StatelessWidget {
  const SeatGrid({
    super.key,
    required this.assignments,
    required this.fixedSeatLabels,
    required this.layout,
    required this.isSeatDisabled,
    required this.onSeatTap,
    required this.seatMarks,
    required this.selectedStudentIds,
  });

  final List<SeatingAssignment> assignments;
  final Map<String, String> fixedSeatLabels;
  final ClassroomLayout layout;
  final bool Function(int row, int col) isSeatDisabled;
  final void Function(int row, int col) onSeatTap;
  final Map<String, SeatMarkType> seatMarks;
  final Set<String> selectedStudentIds;

  @override
  Widget build(BuildContext context) {
    final bySeat = <String, SeatingAssignment>{
      for (final assignment in assignments)
        seatKey(assignment.seat): assignment,
    };
    return Column(
      children: [
        for (var row = 0; row < layout.rows; row++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                for (var col = 0; col < layout.cols; col++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Builder(builder: (context) {
                        final key = seatKey(SeatPosition(row: row, col: col));
                        final assignment = bySeat[key];
                        return _SeatCell(
                          assignment: assignment,
                          fixedSeatLabel: fixedSeatLabels[key],
                          disabled: isSeatDisabled(row, col),
                          markType: seatMarks[key],
                          selected: assignment != null &&
                              selectedStudentIds
                                  .contains(assignment.student.id),
                          onTap: () => onSeatTap(row, col),
                        );
                      }),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _SeatCell extends StatelessWidget {
  const _SeatCell({
    required this.assignment,
    required this.fixedSeatLabel,
    required this.disabled,
    required this.markType,
    required this.selected,
    required this.onTap,
  });

  final SeatingAssignment? assignment;
  final String? fixedSeatLabel;
  final bool disabled;
  final SeatMarkType? markType;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    Color background = const Color(0xFFFFF8E1);
    if (disabled) {
      background = const Color(0xFFE0E0E0);
    } else if (selected) {
      background = const Color(0xFFBBDEFB);
    } else if (markType == SeatMarkType.warning) {
      background = const Color(0xFFFFE0E0);
    } else if (markType == SeatMarkType.special) {
      background = const Color(0xFFE8F5E9);
    } else if (markType == SeatMarkType.fixed) {
      background = const Color(0xFFFFE082);
    }
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: background,
          border: Border.all(color: Colors.black12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Center(
          child: Text(
            disabled ? '' : (assignment?.student.name ?? fixedSeatLabel ?? ''),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}
