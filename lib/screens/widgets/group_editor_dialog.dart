import 'package:flutter/material.dart';

import '../../algorithm/core/arrange_models.dart';
import '../../algorithm/core/seat_utils.dart';
import '../../models/student_models.dart';

class GroupEditorDialog extends StatefulWidget {
  const GroupEditorDialog({
    super.key,
    required this.layout,
    required this.initialGroups,
  });

  final ClassroomLayout layout;
  final List<SeatGroup> initialGroups;

  @override
  State<GroupEditorDialog> createState() => _GroupEditorDialogState();
}

class _GroupEditorDialogState extends State<GroupEditorDialog> {
  late final List<String> groupIds;
  late String activeGroupId;
  late final Map<String, String> seatToGroup;

  @override
  void initState() {
    super.initState();
    groupIds = widget.initialGroups.isEmpty
        ? List.generate(4, (index) => 'group-${index + 1}')
        : widget.initialGroups.map((group) => group.groupId).toList();
    activeGroupId = groupIds.first;
    seatToGroup = <String, String>{
      for (final group in widget.initialGroups)
        for (final seat in group.seats) seatKey(seat): group.groupId,
    };
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('编辑自定义分组'),
      content: SizedBox(
        width: 560,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.72,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 112),
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var index = 0; index < groupIds.length; index++)
                        ChoiceChip(
                          label: Text('第 ${index + 1} 组'),
                          selected: activeGroupId == groupIds[index],
                          selectedColor: _groupColor(groupIds[index]),
                          onSelected: (_) => setState(
                            () => activeGroupId = groupIds[index],
                          ),
                        ),
                      ActionChip(
                        avatar: const Icon(Icons.add, size: 18),
                        label: const Text('新增组'),
                        onPressed: () => setState(() {
                          final id = _nextGroupId();
                          groupIds.add(id);
                          activeGroupId = id;
                        }),
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.auto_awesome, size: 18),
                        label: const Text('按双人桌生成 4 人组'),
                        onPressed: () => setState(() {
                          _replaceGroups(_buildFourSeatGroupsFromLayout());
                        }),
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('删除当前组'),
                        onPressed: groupIds.length <= 1
                            ? null
                            : () => setState(() {
                                  final removedId = activeGroupId;
                                  groupIds.remove(removedId);
                                  seatToGroup.removeWhere(
                                      (_, value) => value == removedId);
                                  activeGroupId = groupIds.first;
                                }),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                '点击座位可加入当前组，再次点击可移出；自动生成会识别连续双人桌，每两排合成一个 4 人组，不完整双人桌和单独座位不会强行入组。',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (var row = 0; row < widget.layout.rows; row++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              for (var col = 0; col < widget.layout.cols; col++)
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    child: Builder(
                                      builder: (context) {
                                        final key = seatKey(
                                          SeatPosition(row: row, col: col),
                                        );
                                        final disabled =
                                            _isSeatDisabled(row, col);
                                        final groupId = seatToGroup[key];
                                        final label = groupId == null
                                            ? ''
                                            : '第 ${groupIds.indexOf(groupId) + 1} 组';
                                        return InkWell(
                                          onTap: disabled
                                              ? null
                                              : () => setState(() {
                                                    if (groupId ==
                                                        activeGroupId) {
                                                      seatToGroup.remove(key);
                                                    } else {
                                                      seatToGroup[key] =
                                                          activeGroupId;
                                                    }
                                                  }),
                                          child: Container(
                                            constraints: const BoxConstraints(
                                              minHeight: 48,
                                            ),
                                            alignment: Alignment.center,
                                            decoration: BoxDecoration(
                                              color: disabled
                                                  ? const Color(0xFFE0E0E0)
                                                  : groupId == null
                                                      ? const Color(0xFFFFF8E1)
                                                      : _groupColor(groupId),
                                              border: Border.all(
                                                color: activeGroupId == groupId
                                                    ? Colors.black54
                                                    : Colors.black12,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              label,
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => setState(seatToGroup.clear),
          child: const Text('清空'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_buildGroups()),
          child: const Text('保存分组'),
        ),
      ],
    );
  }

  Color _groupColor(String groupId) {
    final index = groupIds.indexOf(groupId);
    final colors = [
      Colors.blue.shade100,
      Colors.green.shade100,
      Colors.orange.shade100,
      Colors.pink.shade100,
      Colors.teal.shade100,
      Colors.purple.shade100,
      Colors.lime.shade100,
      Colors.cyan.shade100,
    ];
    return colors[index % colors.length];
  }

  String _nextGroupId() {
    var index = groupIds.length + 1;
    while (groupIds.contains('group-$index')) {
      index++;
    }
    return 'group-$index';
  }

  void _replaceGroups(List<SeatGroup> groups) {
    groupIds
      ..clear()
      ..addAll(groups.map((group) => group.groupId));
    seatToGroup
      ..clear()
      ..addEntries(
        groups.expand(
          (group) => group.seats.map(
            (seat) => MapEntry(seatKey(seat), group.groupId),
          ),
        ),
      );
    if (groupIds.isEmpty) {
      groupIds.add('group-1');
    }
    activeGroupId = groupIds.first;
  }

  List<SeatGroup> _buildGroups() {
    final groups = <SeatGroup>[];
    for (final groupId in groupIds) {
      final seats = <SeatPosition>[];
      for (final entry in seatToGroup.entries) {
        if (entry.value != groupId) continue;
        final seat = seatFromKey(entry.key);
        if (seat == null) continue;
        seats.add(seat);
      }
      seats.sort(compareSeatPosition);
      if (seats.isNotEmpty) {
        groups.add(SeatGroup(groupId: groupId, seats: seats));
      }
    }
    return groups;
  }

  List<SeatGroup> _buildFourSeatGroupsFromLayout() {
    final disabledKeys = widget.layout.disabledSeats.map(seatKey).toSet();
    final columnPairs = <List<int>>[];
    for (var col = 0; col < widget.layout.cols - 1; col++) {
      final hasAnyDesk = List.generate(widget.layout.rows, (row) => row).any(
        (row) =>
            !disabledKeys.contains(
              seatKey(SeatPosition(row: row, col: col)),
            ) &&
            !disabledKeys.contains(
              seatKey(SeatPosition(row: row, col: col + 1)),
            ),
      );
      if (!hasAnyDesk) {
        continue;
      }
      columnPairs.add([col, col + 1]);
      col++;
    }

    final groups = <SeatGroup>[];
    var groupIndex = 1;
    for (final pair in columnPairs) {
      final deskRows = <int>[];
      for (var row = 0; row < widget.layout.rows; row++) {
        final hasFullDesk = pair.every(
          (col) => !disabledKeys.contains(
            seatKey(SeatPosition(row: row, col: col)),
          ),
        );
        if (hasFullDesk) {
          deskRows.add(row);
        }
      }
      for (var index = 0; index < deskRows.length; index += 2) {
        if (index + 1 >= deskRows.length) {
          break;
        }
        groups.add(
          SeatGroup(
            groupId: 'group-$groupIndex',
            seats: [
              for (final row in [deskRows[index], deskRows[index + 1]])
                for (final col in pair) SeatPosition(row: row, col: col),
            ],
          ),
        );
        groupIndex++;
      }
    }
    return groups;
  }

  bool _isSeatDisabled(int row, int col) {
    return widget.layout.disabledSeats
        .any((seat) => seat.row == row && seat.col == col);
  }
}
