import 'package:flutter/material.dart';

import '../../algorithm/seat_arranger.dart';

String groupingModeLabel(GroupingModeType type) {
  return switch (type) {
    GroupingModeType.noGrouping => '不分组',
    GroupingModeType.userDefinedGroup => '使用自定义分组',
  };
}

String pairingStrategyLabel(PairingStrategyType type) {
  return switch (type) {
    PairingStrategyType.leaderHelper => '优生带差生',
    PairingStrategyType.subjectComplement => '优势学科互补',
  };
}

class ArrangeConfigDialog extends StatefulWidget {
  const ArrangeConfigDialog({
    super.key,
    required this.initialGroupingMode,
    required this.initialPairingStrategy,
    required this.initialRankGapThreshold,
    required this.initialUserDefinedGroups,
    required this.groupingSummary,
    required this.onEditGroups,
  });

  final GroupingModeType initialGroupingMode;
  final PairingStrategyType initialPairingStrategy;
  final int initialRankGapThreshold;
  final List<SeatGroup> initialUserDefinedGroups;
  final String Function(GroupingModeType mode, List<SeatGroup> groups)
      groupingSummary;
  final Future<List<SeatGroup>?> Function(List<SeatGroup> currentGroups)
      onEditGroups;

  @override
  State<ArrangeConfigDialog> createState() => _ArrangeConfigDialogState();
}

class _ArrangeConfigDialogState extends State<ArrangeConfigDialog> {
  late GroupingModeType groupingMode;
  late PairingStrategyType pairingStrategy;
  late List<SeatGroup> userDefinedGroups;
  late final TextEditingController rankGapController;

  @override
  void initState() {
    super.initState();
    groupingMode = widget.initialGroupingMode;
    pairingStrategy = widget.initialPairingStrategy;
    userDefinedGroups = widget.initialUserDefinedGroups;
    rankGapController = TextEditingController(
      text: widget.initialRankGapThreshold.toString(),
    );
  }

  @override
  void dispose() {
    rankGapController.dispose();
    super.dispose();
  }

  void _dismissKeyboard() {
    FocusManager.instance.primaryFocus?.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('排座方案'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<GroupingModeType>(
              initialValue: groupingMode,
              onTap: _dismissKeyboard,
              decoration: const InputDecoration(
                labelText: '分组模式',
                border: OutlineInputBorder(),
              ),
              items: GroupingModeType.values
                  .map(
                    (value) => DropdownMenuItem(
                      value: value,
                      child: Text(groupingModeLabel(value)),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value == null) return;
                setState(() => groupingMode = value);
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<PairingStrategyType>(
              initialValue: pairingStrategy,
              onTap: _dismissKeyboard,
              decoration: const InputDecoration(
                labelText: '搭配策略',
                border: OutlineInputBorder(),
              ),
              items: PairingStrategyType.values
                  .map(
                    (value) => DropdownMenuItem(
                      value: value,
                      child: Text(pairingStrategyLabel(value)),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value == null) return;
                setState(() => pairingStrategy = value);
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: rankGapController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '同桌名次差阈值',
                border: OutlineInputBorder(),
              ),
            ),
            if (groupingMode == GroupingModeType.userDefinedGroup) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.groupingSummary(groupingMode, userDefinedGroups),
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      _dismissKeyboard();
                      final groups = await widget.onEditGroups(
                        userDefinedGroups,
                      );
                      if (groups == null) return;
                      if (!mounted) return;
                      setState(() => userDefinedGroups = groups);
                    },
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('编辑分组'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            ArrangeConfigDialogResult(
              groupingMode: groupingMode,
              pairingStrategy: pairingStrategy,
              userDefinedGroups: userDefinedGroups,
              rankGapText: rankGapController.text,
            ),
          ),
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class ArrangeConfigDialogResult {
  const ArrangeConfigDialogResult({
    required this.groupingMode,
    required this.pairingStrategy,
    required this.userDefinedGroups,
    required this.rankGapText,
  });

  final GroupingModeType groupingMode;
  final PairingStrategyType pairingStrategy;
  final List<SeatGroup> userDefinedGroups;
  final String rankGapText;
}
