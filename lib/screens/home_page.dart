import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:image_gallery_saver_plus/image_gallery_saver_plus.dart';
import 'package:screenshot/screenshot.dart';

import '../algorithm/seat_arranger.dart';
import '../models/student_models.dart';
import '../services/excel_import_service.dart';

enum _SeatMarkType { fixed, special, warning }

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final ExcelImportService _excelService = ExcelImportService();
  final SeatArranger _arranger = SeatArranger();
  final ScreenshotController _screenshotController = ScreenshotController();

  List<Student> _students = <Student>[];
  List<SeatingAssignment> _assignments = <SeatingAssignment>[];
  ClassroomLayout _layout = const ClassroomLayout(rows: 7, cols: 8);

  bool _loading = false;
  bool _layoutConfigured = false;
  bool _editingLayout = false;
  bool _editingFixedSeats = false;
  bool _adjustingSeats = false;

  String? _swapFirstStudentId;
  String? _swapSecondStudentId;
  List<SeatingAssignment>? _lastSwapAssignments;
  final TextEditingController _rankGapController = TextEditingController(
    text: '15',
  );

  final Map<String, String> _fixedSeatStudentMap = <String, String>{};
  final List<StudentPairConstraint> _pairConstraints =
      <StudentPairConstraint>[];
  List<SeatGroup> _userDefinedGroups = <SeatGroup>[];
  GroupingModeType _groupingMode = GroupingModeType.noGrouping;
  PairingStrategyType _pairingStrategy = PairingStrategyType.leaderHelper;
  int _rankGapThreshold = 15;

  bool get _canArrangeSeats {
    return !_loading &&
        _students.isNotEmpty &&
        _layoutConfigured &&
        !_editingLayout &&
        !_editingFixedSeats &&
        !_adjustingSeats;
  }

  bool get _canConfirmSwap {
    return _swapFirstStudentId != null && _swapSecondStudentId != null;
  }

  bool get _canUndoLastSwap {
    return _lastSwapAssignments != null && _lastSwapAssignments!.isNotEmpty;
  }

  void _resetAllState() {
    setState(() {
      _students = <Student>[];
      _assignments = <SeatingAssignment>[];
      _layout = const ClassroomLayout(rows: 7, cols: 8);
      _loading = false;
      _layoutConfigured = false;
      _editingLayout = false;
      _editingFixedSeats = false;
      _adjustingSeats = false;
      _swapFirstStudentId = null;
      _swapSecondStudentId = null;
      _lastSwapAssignments = null;
      _fixedSeatStudentMap.clear();
      _pairConstraints.clear();
      _userDefinedGroups = <SeatGroup>[];
      _groupingMode = GroupingModeType.noGrouping;
      _pairingStrategy = PairingStrategyType.leaderHelper;
      _rankGapThreshold = 15;
      _rankGapController.text = '15';
    });
  }

  Future<void> _pickAndImportExcel() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['xlsx'],
    );
    if (result == null || result.files.isEmpty) return;
    final filePath = result.files.single.path;
    if (filePath == null || filePath.isEmpty) return;

    setState(() => _loading = true);
    try {
      final students = await _excelService.importFromExcelPath(filePath);
      setState(() {
        _students = students;
        _assignments = <SeatingAssignment>[];
        _layoutConfigured = false;
        _editingLayout = false;
        _editingFixedSeats = false;
        _adjustingSeats = false;
        _swapFirstStudentId = null;
        _swapSecondStudentId = null;
        _lastSwapAssignments = null;
        _fixedSeatStudentMap.clear();
        _pairConstraints.clear();
        _userDefinedGroups = <SeatGroup>[];
        _groupingMode = GroupingModeType.noGrouping;
        _pairingStrategy = PairingStrategyType.leaderHelper;
        _rankGapThreshold = 15;
        _rankGapController.text = '15';
      });
      _showSnackBar(
        students.isEmpty
            ? '导入完成，但没有识别到有效学生数据。'
            : '导入成功，共导入 ${students.length} 名学生。',
      );
    } on ExcelImportException catch (e) {
      _showSnackBar(e.message);
    } catch (e) {
      _showSnackBar('导入失败：$e');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _startEditLayout() async {
    final rowController = TextEditingController(text: _layout.rows.toString());
    final colController = TextEditingController(text: _layout.cols.toString());
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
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
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('保存'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;

      final rows = int.tryParse(rowController.text.trim());
      final cols = int.tryParse(colController.text.trim());
      if (rows == null || cols == null || rows <= 0 || cols <= 0) {
        _showSnackBar('请输入有效的行数和列数。');
        return;
      }

      final filteredDisabled = _layout.disabledSeats
          .where((seat) => seat.row < rows && seat.col < cols)
          .toList();

      setState(() {
        _layout = ClassroomLayout(
          rows: rows,
          cols: cols,
          disabledSeats: filteredDisabled,
        );
        _userDefinedGroups = _filterGroupsForLayout(
          _userDefinedGroups,
          rows,
          cols,
          filteredDisabled,
        );
        _layoutConfigured = true;
        _editingLayout = true;
        _editingFixedSeats = false;
        _adjustingSeats = false;
        _swapFirstStudentId = null;
        _swapSecondStudentId = null;
      });
    } finally {
      rowController.dispose();
      colController.dispose();
    }
  }

  Future<void> _arrangeSeats() async {
    if (_students.isEmpty) {
      _showSnackBar('请先导入学生数据。');
      return;
    }
    if (!_layoutConfigured) {
      _showSnackBar('请先完成教室布局后再自动排座。');
      return;
    }
    if (_editingLayout || _editingFixedSeats || _adjustingSeats) {
      _showSnackBar('请先结束当前编辑模式后再自动排座。');
      return;
    }
    final available = _availableSeatCount(_layout);
    if (_students.length > available) {
      _showSnackBar('可用座位不足：当前有 ${_students.length} 名学生，仅有 $available 个可用座位。');
      return;
    }
    if (_groupingMode == GroupingModeType.userDefinedGroup &&
        _userDefinedGroups.isEmpty) {
      _showSnackBar('请先在排座方案中编辑自定义分组。');
      return;
    }

    final config = ArrangeConfig(
      groupingMode: _groupingMode,
      pairingStrategy: _pairingStrategy,
      rankGapThreshold: _rankGapThreshold,
      userDefinedGroups: _userDefinedGroups,
    );

    final assignments = _arranger.arrange(
      students: _students,
      layout: _layout,
      fixedSeatStudentMap: _fixedSeatStudentMap,
      pairConstraints: _pairConstraints,
      config: config,
    );

    setState(() {
      _assignments = assignments;
      _adjustingSeats = false;
      _swapFirstStudentId = null;
      _swapSecondStudentId = null;
      _lastSwapAssignments = null;
    });

    final unmet = _buildUnmetRuleMessages(_currentRuleCheck());
    if (unmet.isNotEmpty) {
      await _showAutoDismissNotice('规则提醒', unmet.take(2).toList());
    }
  }

  Future<bool> _confirmExportIfNeeded(String exportTarget) async {
    final warnings = <String>[];
    if (_assignments.isEmpty) {
      warnings.add('当前还没有排座结果，导出内容可能为空。');
    }
    final unassigned = _students.length - _assignments.length;
    if (unassigned > 0) {
      warnings.add('仍有 $unassigned 名学生尚未安排座位。');
    }
    if (_assignments.isNotEmpty) {
      warnings.addAll(_buildUnmetRuleMessages(_currentRuleCheck()));
    }
    if (_editingLayout || _editingFixedSeats || _adjustingSeats) {
      warnings.add('当前仍处于编辑模式，导出结果可能不是最终版本。');
    }
    if (warnings.isEmpty) return true;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('导出提醒'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('导出$exportTarget前，请确认以下内容：'),
              const SizedBox(height: 8),
              ...warnings.map((w) => Text('- $w')),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('继续导出'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _showExportOptions() async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.image_outlined),
              title: const Text('导出图片'),
              onTap: () async {
                Navigator.of(context).pop();
                final confirmed = await _confirmExportIfNeeded('图片');
                if (!confirmed) return;
                await _exportAsImage();
              },
            ),
            ListTile(
              leading: const Icon(Icons.table_chart_outlined),
              title: const Text('导出 CSV'),
              onTap: () async {
                Navigator.of(context).pop();
                final confirmed = await _confirmExportIfNeeded('CSV');
                if (!confirmed) return;
                await _exportAsCsv();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportAsImage() async {
    try {
      final Uint8List? bytes =
          await _screenshotController.capture(pixelRatio: 2);
      if (bytes == null) throw Exception('截图失败');
      final name = 'seat_map_${DateTime.now().millisecondsSinceEpoch}';
      final result = await ImageGallerySaverPlus.saveImage(bytes,
          quality: 100, name: name);
      final ok = (result['isSuccess'] == true) || (result['isSuccess'] == 1);
      if (!ok) throw Exception('保存失败：$result');
      if (!mounted) return;
      await _showExportSuccessDialog(
        title: '图片已导出',
        filePath: '已保存到相册：$name',
      );
    } catch (e) {
      _showSnackBar('图片导出失败：$e');
    }
  }

  Future<void> _exportAsCsv() async {
    try {
      final bySeat = <String, String>{
        for (final a in _assignments)
          '${a.seat.row}-${a.seat.col}': a.student.name,
      };
      final buffer = StringBuffer('\uFEFF');
      for (var row = 0; row < _layout.rows; row++) {
        final cells = <String>[];
        for (var col = 0; col < _layout.cols; col++) {
          final disabled = _isSeatDisabled(row, col);
          final name = disabled ? '' : (bySeat['$row-$col'] ?? '');
          cells.add(_csvEscape(name));
        }
        buffer.writeln(cells.join(','));
      }
      final file = await _writeTextFile(
        text: buffer.toString(),
        fileName:
            'seat_arrangement_${DateTime.now().millisecondsSinceEpoch}.csv',
      );
      final savePath = await FlutterFileDialog.saveFile(
        params: SaveFileDialogParams(
          sourceFilePath: file.path,
          fileName: file.uri.pathSegments.last,
        ),
      );
      if (savePath == null) throw Exception('已取消保存');
      if (!mounted) return;
      await _showExportSuccessDialog(title: 'CSV 已导出', filePath: savePath);
    } catch (e) {
      _showSnackBar('CSV 导出失败：$e');
    }
  }

  Future<File> _writeTextFile(
      {required String text, required String fileName}) async {
    final dir = Directory('${Directory.systemTemp.path}/seat_planner_exports');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final file = File('${dir.path}/$fileName');
    await file.writeAsString(text, flush: true);
    return file;
  }

  Future<void> _showExportSuccessDialog(
      {required String title, required String filePath}) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SelectableText(filePath),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  Future<void> _showAutoDismissNotice(
      String title, List<String> messages) async {
    if (!mounted || messages.isEmpty) return;
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: messages.map((m) => Text('• $m')).toList(),
        ),
      ),
    );
    await Future.delayed(const Duration(seconds: 2));
    if (!mounted) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    if (navigator.canPop()) {
      navigator.pop();
    }
  }

  Future<void> _showFixedSeatDialog(int row, int col) async {
    if (_isSeatDisabled(row, col)) {
      _showSnackBar('不可用座位不能设置固定座位。');
      return;
    }
    final seatKey = '$row-$col';
    final currentId = _fixedSeatStudentMap[seatKey];
    final fixedStudentIds = _fixedSeatStudentMap.entries
        .where((entry) => entry.key != seatKey)
        .map((entry) => entry.value)
        .toSet();
    final availableStudents = _students
        .where((student) => !fixedStudentIds.contains(student.id))
        .toList();

    final result = await showDialog<String?>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('固定座位（第 ${row + 1} 行，第 ${col + 1} 列）'),
        content: SizedBox(
          width: 360,
          height: 360,
          child: Column(
            children: [
              ListTile(
                leading: Icon(
                  currentId == null
                      ? Icons.check_circle
                      : Icons.circle_outlined,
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
      ),
    );
    if (result == null) return;

    setState(() {
      final studentId = result.isEmpty ? null : result;
      if (studentId != null) {
        _fixedSeatStudentMap.removeWhere((key, value) => value == studentId);
      }
      if (studentId == null) {
        _fixedSeatStudentMap.remove(seatKey);
      } else {
        _fixedSeatStudentMap[seatKey] = studentId;
      }
    });
  }

  Future<void> _showAddConstraintDialog() async {
    if (_students.length < 2) {
      _showSnackBar('至少需要两名学生才能添加特殊约束。');
      return;
    }
    String? studentAId = _students.first.id;
    String? studentBId = _students[1].id;
    PairConstraintType type = PairConstraintType.mustDeskMate;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInnerState) => AlertDialog(
          title: const Text('添加特殊约束'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: studentAId,
                decoration: const InputDecoration(labelText: '学生甲'),
                items: _students
                    .map((student) => DropdownMenuItem<String>(
                        value: student.id, child: Text(student.name)))
                    .toList(),
                onChanged: (value) => setInnerState(() => studentAId = value),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: studentBId,
                decoration: const InputDecoration(labelText: '学生乙'),
                items: _students
                    .map((student) => DropdownMenuItem<String>(
                        value: student.id, child: Text(student.name)))
                    .toList(),
                onChanged: (value) => setInnerState(() => studentBId = value),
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
                  if (value != null) setInnerState(() => type = value);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('添加'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || studentAId == null || studentBId == null) return;
    if (studentAId == studentBId) {
      _showSnackBar('特殊约束必须选择两名不同的学生。');
      return;
    }
    final exists = _pairConstraints.any((constraint) {
      final samePair = (constraint.studentAId == studentAId &&
              constraint.studentBId == studentBId) ||
          (constraint.studentAId == studentBId &&
              constraint.studentBId == studentAId);
      return samePair && constraint.type == type;
    });
    if (exists) {
      _showSnackBar('该特殊约束已存在。');
      return;
    }
    setState(() {
      _pairConstraints.add(StudentPairConstraint(
          type: type, studentAId: studentAId!, studentBId: studentBId!));
    });
  }

  void _removeConstraint(StudentPairConstraint constraint) {
    setState(() {
      _pairConstraints.remove(constraint);
    });
  }

  void _handleSeatTap(int row, int col) {
    if (_editingLayout) {
      _toggleSeatEnabled(row, col);
      return;
    }
    if (_editingFixedSeats) {
      _showFixedSeatDialog(row, col);
      return;
    }
    if (_adjustingSeats) {
      _handleSwapSeatTap(row, col);
    }
  }

  void _handleSwapSeatTap(int row, int col) {
    final assignment = _assignmentAt(row, col);
    if (assignment == null) {
      _showSnackBar('该座位上没有学生，无法换座。');
      return;
    }
    if (_swapFirstStudentId == null) {
      setState(() {
        _swapFirstStudentId = assignment.student.id;
        _swapSecondStudentId = null;
      });
      return;
    }
    if (_swapFirstStudentId == assignment.student.id) {
      setState(() {
        _swapFirstStudentId = null;
        _swapSecondStudentId = null;
      });
      return;
    }
    setState(() {
      _swapSecondStudentId = assignment.student.id;
    });
  }

  void _confirmSwap(String firstId, String secondId) {
    final previousAssignments = [..._assignments];
    final list = [..._assignments];
    final i = list.indexWhere((item) => item.student.id == firstId);
    final j = list.indexWhere((item) => item.student.id == secondId);
    if (i == -1 || j == -1) return;

    final firstSeatKey = '${list[i].seat.row}-${list[i].seat.col}';
    final secondSeatKey = '${list[j].seat.row}-${list[j].seat.col}';
    if (_fixedSeatStudentMap.containsKey(firstSeatKey) ||
        _fixedSeatStudentMap.containsKey(secondSeatKey)) {
      _showSnackBar('固定座位不能参与手动换座。');
      return;
    }

    final firstStudent = list[i].student;
    final secondStudent = list[j].student;
    list[i] = SeatingAssignment(seat: list[i].seat, student: secondStudent);
    list[j] = SeatingAssignment(seat: list[j].seat, student: firstStudent);

    final ruleCheck = _arranger.checkRules(
      assignments: list,
      fixedSeatStudentMap: _fixedSeatStudentMap,
      pairConstraints: _pairConstraints,
    );
    if (!ruleCheck.allSatisfied) {
      final summary = _buildUnmetRuleMessages(ruleCheck).take(2).join('；');
      _showSnackBar('换座后会破坏当前规则：$summary');
      return;
    }

    setState(() {
      _assignments = list;
      _lastSwapAssignments = previousAssignments;
      _swapFirstStudentId = null;
      _swapSecondStudentId = null;
    });
  }

  void _applyPendingSwap() {
    if (_canConfirmSwap) {
      _confirmSwap(_swapFirstStudentId!, _swapSecondStudentId!);
    }
  }

  void _undoLastSwap() {
    if (!_canUndoLastSwap) return;
    setState(() {
      _assignments = [..._lastSwapAssignments!];
      _lastSwapAssignments = null;
      _swapFirstStudentId = null;
      _swapSecondStudentId = null;
    });
  }

  void _toggleSeatEnabled(int row, int col) {
    final nextDisabled = [..._layout.disabledSeats];
    final index =
        nextDisabled.indexWhere((seat) => seat.row == row && seat.col == col);
    if (index >= 0) {
      nextDisabled.removeAt(index);
    } else {
      nextDisabled.add(SeatPosition(row: row, col: col));
      _fixedSeatStudentMap.remove('$row-$col');
      _userDefinedGroups = _removeSeatFromGroups(
        _userDefinedGroups,
        row,
        col,
      );
      _assignments = _assignments
          .where((a) => a.seat.row != row || a.seat.col != col)
          .toList();
    }
    setState(() {
      _layout = ClassroomLayout(
          rows: _layout.rows, cols: _layout.cols, disabledSeats: nextDisabled);
    });
  }

  int _availableSeatCount(ClassroomLayout layout) {
    return layout.rows * layout.cols - layout.disabledSeats.length;
  }

  bool _isSeatDisabled(int row, int col) {
    return _layout.disabledSeats
        .any((seat) => seat.row == row && seat.col == col);
  }

  SeatingAssignment? _assignmentAt(int row, int col) {
    for (final assignment in _assignments) {
      if (assignment.seat.row == row && assignment.seat.col == col) {
        return assignment;
      }
    }
    return null;
  }

  Student? _studentById(String? id) {
    if (id == null) return null;
    for (final student in _students) {
      if (student.id == id) return student;
    }
    return null;
  }

  String _studentNameById(String? id) {
    return _studentById(id)?.name ?? '未知学生';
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

  String _groupingModeLabel(GroupingModeType type) {
    return switch (type) {
      GroupingModeType.noGrouping => '不分组',
      GroupingModeType.userDefinedGroup => '使用自定义分组',
    };
  }

  String _pairingStrategyLabel(PairingStrategyType type) {
    return switch (type) {
      PairingStrategyType.leaderHelper => '优生带差生',
      PairingStrategyType.subjectComplement => '优势学科互补',
    };
  }

  String _groupingSummary([GroupingModeType? mode]) {
    if ((mode ?? _groupingMode) == GroupingModeType.noGrouping) {
      return '不分组';
    }
    final seatCount = _userDefinedGroups.fold<int>(
      0,
      (sum, group) => sum + group.seats.length,
    );
    return _userDefinedGroups.isEmpty
        ? '自定义分组：未设置'
        : '自定义分组：${_userDefinedGroups.length} 组，$seatCount 个座位';
  }

  List<SeatGroup> _filterGroupsForLayout(
    List<SeatGroup> groups,
    int rows,
    int cols,
    List<SeatPosition> disabledSeats,
  ) {
    final disabledKeys = disabledSeats.map(_seatKey).toSet();
    final usedSeatKeys = <String>{};
    final result = <SeatGroup>[];
    for (final group in groups) {
      final seats = <SeatPosition>[];
      for (final seat in group.seats) {
        final key = _seatKey(seat);
        if (seat.row < 0 ||
            seat.row >= rows ||
            seat.col < 0 ||
            seat.col >= cols ||
            disabledKeys.contains(key) ||
            !usedSeatKeys.add(key)) {
          continue;
        }
        seats.add(seat);
      }
      if (seats.isNotEmpty) {
        result.add(SeatGroup(groupId: group.groupId, seats: seats));
      }
    }
    return result;
  }

  List<SeatGroup> _removeSeatFromGroups(
    List<SeatGroup> groups,
    int row,
    int col,
  ) {
    final seatKey = '$row-$col';
    return [
      for (final group in groups)
        SeatGroup(
          groupId: group.groupId,
          seats:
              group.seats.where((seat) => _seatKey(seat) != seatKey).toList(),
        ),
    ].where((group) => group.seats.isNotEmpty).toList();
  }

  String _seatKey(SeatPosition seat) => '${seat.row}-${seat.col}';

  List<SeatGroup> _buildFourSeatGroupsFromLayout(ClassroomLayout layout) {
    final disabledKeys = layout.disabledSeats.map(_seatKey).toSet();
    final columnPairs = <List<int>>[];
    for (var col = 0; col < layout.cols - 1; col++) {
      final hasAnyDesk = List.generate(layout.rows, (row) => row).any(
        (row) =>
            !disabledKeys.contains('$row-$col') &&
            !disabledKeys.contains('$row-${col + 1}'),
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
      for (var row = 0; row < layout.rows; row++) {
        final hasFullDesk = pair.every(
          (col) => !disabledKeys.contains('$row-$col'),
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

  RuleCheckResult _currentRuleCheck() {
    return _arranger.checkRules(
      assignments: _assignments,
      fixedSeatStudentMap: _fixedSeatStudentMap,
      pairConstraints: _pairConstraints,
    );
  }

  List<String> _buildUnmetRuleMessages(RuleCheckResult ruleCheck) {
    final messages = <String>[];
    for (final status in ruleCheck.fixedSeatStatuses) {
      if (!status.isSatisfied) {
        messages.add(
            '固定座位未满足：${_studentNameById(status.expectedStudentId)} 不在座位 ${status.seatKey}');
      }
    }
    for (final status in ruleCheck.pairConstraintStatuses) {
      if (status.isSatisfied) continue;
      final aName = _studentNameById(status.constraint.studentAId);
      final bName = _studentNameById(status.constraint.studentBId);
      if (status.studentASeat == null || status.studentBSeat == null) {
        messages.add('特殊约束未满足：$aName 和 $bName 未全部安排到座位'
            '（${_constraintTypeLabel(status.constraint.type)}）');
        continue;
      }
      final message = switch (status.constraint.type) {
        PairConstraintType.mustAdjacent => '必须相邻未满足：$aName 和 $bName 没有成为同桌或前后排',
        PairConstraintType.cannotAdjacent => '不能相邻未满足：$aName 和 $bName 成为同桌或前后排',
        PairConstraintType.mustDeskMate => '必须同桌未满足：$aName 和 $bName 没有成为同桌',
        PairConstraintType.mustFrontBack => '必须前后排未满足：$aName 和 $bName 没有成为前后排',
        PairConstraintType.avoidDeskMate => '避免同桌未满足：$aName 和 $bName 成为同桌',
        PairConstraintType.avoidFrontBack => '避免前后排未满足：$aName 和 $bName 成为前后排',
      };
      messages.add(message);
    }
    return messages;
  }

  Map<String, _SeatMarkType> _buildSeatMarkMap(RuleCheckResult ruleCheck) {
    final marks = <String, _SeatMarkType>{};
    for (final key in _fixedSeatStudentMap.keys) {
      marks[key] = _SeatMarkType.fixed;
    }
    for (final status in ruleCheck.pairConstraintStatuses) {
      if (status.studentASeat == null || status.studentBSeat == null) continue;
      final markType =
          status.isSatisfied ? _SeatMarkType.special : _SeatMarkType.warning;
      marks['${status.studentASeat!.row}-${status.studentASeat!.col}'] =
          markType;
      marks['${status.studentBSeat!.row}-${status.studentBSeat!.col}'] =
          markType;
    }
    return marks;
  }

  Map<String, String> _buildFixedSeatLabelMap() {
    final result = <String, String>{};
    for (final entry in _fixedSeatStudentMap.entries) {
      final student = _studentById(entry.value);
      if (student != null) result[entry.key] = student.name;
    }
    return result;
  }

  String _csvEscape(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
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

  String _studentSummary(Student student) {
    final rankText = student.rank == null ? '-' : student.rank.toString();
    final totalText = _scoreText(student, const ['总分', '总成绩', '总计']);
    final chineseText = _scoreText(student, const ['语文', '语文成绩']);
    final mathText = _scoreText(student, const ['数学', '数学成绩']);
    final englishText = _scoreText(student, const ['外语', '英语', '英文', '英语成绩']);
    return '${student.name} / 排名：$rankText / 总分：$totalText / 语文：$chineseText / 数学：$mathText / 外语：$englishText';
  }

  String _strongestSubjectLabel(Student student) {
    final subjects = {
      '语文': double.tryParse(_scoreText(student, const ['语文', '语文成绩'])) ?? 0,
      '数学': double.tryParse(_scoreText(student, const ['数学', '数学成绩'])) ?? 0,
      '外语': double.tryParse(
              _scoreText(student, const ['外语', '英语', '英文', '英语成绩'])) ??
          0,
    };
    final best = subjects.entries.reduce((a, b) => a.value >= b.value ? a : b);
    return best.value <= 0 ? '未知' : best.key;
  }

  List<_DeskMateDiagnostic> _deskMateDiagnostics() {
    final diagnostics = <_DeskMateDiagnostic>[];
    final seenPairs = <String>{};
    for (var i = 0; i < _assignments.length; i++) {
      for (var j = i + 1; j < _assignments.length; j++) {
        final first = _assignments[i];
        final second = _assignments[j];
        if (first.seat.row != second.seat.row ||
            (first.seat.col - second.seat.col).abs() != 1) {
          continue;
        }
        final pairKey = [first.student.id, second.student.id]..sort();
        if (!seenPairs.add(pairKey.join('|'))) {
          continue;
        }
        final firstRank = first.student.rank;
        final secondRank = second.student.rank;
        diagnostics.add(
          _DeskMateDiagnostic(
            first: first.student,
            second: second.student,
            rankGap: firstRank == null || secondRank == null
                ? null
                : (firstRank - secondRank).abs(),
          ),
        );
      }
    }
    diagnostics.sort((a, b) => (b.rankGap ?? 0).compareTo(a.rankGap ?? 0));
    return diagnostics;
  }

  Set<String> _studentIdsWithDeskMate(List<_DeskMateDiagnostic> diagnostics) {
    return {
      for (final diagnostic in diagnostics) ...[
        diagnostic.first.id,
        diagnostic.second.id,
      ],
    };
  }

  List<_GroupDiagnostic> _groupDiagnostics() {
    if (_groupingMode != GroupingModeType.userDefinedGroup ||
        _userDefinedGroups.isEmpty) {
      return const [];
    }
    final bySeat = {
      for (final assignment in _assignments)
        _seatKey(assignment.seat): assignment.student,
    };
    final diagnostics = <_GroupDiagnostic>[];
    for (var index = 0; index < _userDefinedGroups.length; index++) {
      final group = _userDefinedGroups[index];
      final students = [
        for (final seat in group.seats)
          if (bySeat[_seatKey(seat)] != null) bySeat[_seatKey(seat)]!,
      ]..sort((a, b) => (a.rank ?? 9999).compareTo(b.rank ?? 9999));
      if (students.isEmpty) {
        continue;
      }
      final ranks = students.where((student) => student.rank != null).toList();
      final averageRank = ranks.isEmpty
          ? null
          : ranks.fold<double>(0, (sum, student) => sum + student.rank!) /
              ranks.length;
      diagnostics.add(
        _GroupDiagnostic(
          label: '第 ${index + 1} 组',
          students: students,
          averageRank: averageRank,
        ),
      );
    }
    return diagnostics;
  }

  Widget _buildResultDiagnostics(RuleCheckResult ruleCheck) {
    final deskMates = _deskMateDiagnostics();
    final pairedStudentIds = _studentIdsWithDeskMate(deskMates);
    final singleStudents = _assignments
        .where(
            (assignment) => !pairedStudentIds.contains(assignment.student.id))
        .map((assignment) => assignment.student)
        .toList()
      ..sort((a, b) => (a.rank ?? 9999).compareTo(b.rank ?? 9999));
    final maxRankGap = deskMates.isEmpty
        ? 0
        : deskMates
            .map((diagnostic) => diagnostic.rankGap ?? 0)
            .reduce((a, b) => a > b ? a : b);
    final overThresholdCount = deskMates
        .where((diagnostic) =>
            diagnostic.rankGap != null &&
            diagnostic.rankGap! > _rankGapThreshold)
        .length;
    final groupDiagnostics = _groupDiagnostics();
    final unmet = _buildUnmetRuleMessages(ruleCheck);

    return Card(
      margin: EdgeInsets.zero,
      color: const Color(0xFFF8FAFC),
      child: ExpansionTile(
        initiallyExpanded: _assignments.isNotEmpty,
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        title: const Text('结果诊断'),
        subtitle: Text(
          _assignments.isEmpty
              ? '自动排座后显示同桌、阈值和小组诊断'
              : '同桌 ${deskMates.length} 对，最大名次差 $maxRankGap，'
                  '${overThresholdCount == 0 ? '未超过阈值' : '$overThresholdCount 对超过阈值'}',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _DiagnosticChip(label: '已排座', value: '${_assignments.length}'),
                _DiagnosticChip(label: '同桌', value: '${deskMates.length} 对'),
                _DiagnosticChip(
                    label: '无同桌', value: '${singleStudents.length} 人'),
                _DiagnosticChip(label: '名次阈值', value: '$_rankGapThreshold'),
                _DiagnosticChip(label: '最大差距', value: '$maxRankGap'),
                _DiagnosticChip(
                  label: '规则',
                  value: unmet.isEmpty ? '全部满足' : '${unmet.length} 项提醒',
                ),
              ],
            ),
          ),
          if (singleStudents.isNotEmpty) ...[
            const SizedBox(height: 12),
            _DiagnosticSection(
              title: '无同桌座位',
              children: [
                Text(
                  singleStudents
                      .map((student) =>
                          '${student.name}（第${student.rank ?? '-'}名/${_strongestSubjectLabel(student)}）')
                      .join('，'),
                ),
              ],
            ),
          ],
          if (deskMates.isNotEmpty) ...[
            const SizedBox(height: 12),
            _DiagnosticSection(
              title: '名次差最大的同桌',
              children: [
                for (final diagnostic in deskMates.take(5))
                  Text(
                    '${diagnostic.first.name}（第${diagnostic.first.rank ?? '-'}名/'
                    '${_strongestSubjectLabel(diagnostic.first)}） <-> '
                    '${diagnostic.second.name}（第${diagnostic.second.rank ?? '-'}名/'
                    '${_strongestSubjectLabel(diagnostic.second)}）'
                    '，差距 ${diagnostic.rankGap ?? '-'}',
                  ),
              ],
            ),
          ],
          if (groupDiagnostics.isNotEmpty) ...[
            const SizedBox(height: 12),
            _DiagnosticSection(
              title: '小组概览',
              children: [
                for (final group in groupDiagnostics)
                  Text(
                    '${group.label}：平均名次 '
                    '${group.averageRank?.toStringAsFixed(1) ?? '-'}，'
                    '${group.students.map((student) => '${student.name}(第${student.rank ?? '-'}名/${_strongestSubjectLabel(student)})').join('，')}',
                  ),
              ],
            ),
          ],
          if (unmet.isNotEmpty) ...[
            const SizedBox(height: 12),
            _DiagnosticSection(
              title: '规则提醒',
              children: [for (final message in unmet) Text(message)],
            ),
          ],
        ],
      ),
    );
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _rankGapController.dispose();
    super.dispose();
  }

  Future<void> _showStudentListDialog() async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('学生列表'),
        content: SizedBox(
          width: 520,
          height: 420,
          child: _students.isEmpty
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
                        itemCount: _students.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final student = _students[index];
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
      ),
    );
  }

  Future<void> _showGroupEditorDialog() async {
    if (!_layoutConfigured) {
      _showSnackBar('请先完成教室布局后再编辑分组。');
      return;
    }
    if (_editingLayout || _editingFixedSeats || _adjustingSeats) {
      _showSnackBar('请先结束当前编辑模式后再编辑分组。');
      return;
    }

    final validGroups = _filterGroupsForLayout(
      _userDefinedGroups,
      _layout.rows,
      _layout.cols,
      _layout.disabledSeats,
    );
    final groupIds = validGroups.isEmpty
        ? List.generate(4, (index) => 'group-${index + 1}')
        : validGroups.map((group) => group.groupId).toList();
    var activeGroupId = groupIds.first;
    final seatToGroup = <String, String>{
      for (final group in validGroups)
        for (final seat in group.seats) _seatKey(seat): group.groupId,
    };

    Color groupColor(String groupId) {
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

    String nextGroupId() {
      var index = groupIds.length + 1;
      while (groupIds.contains('group-$index')) {
        index++;
      }
      return 'group-$index';
    }

    void replaceGroups(List<SeatGroup> groups) {
      groupIds
        ..clear()
        ..addAll(groups.map((group) => group.groupId));
      seatToGroup
        ..clear()
        ..addEntries(
          groups.expand(
            (group) => group.seats.map(
              (seat) => MapEntry(_seatKey(seat), group.groupId),
            ),
          ),
        );
      if (groupIds.isEmpty) {
        groupIds.add('group-1');
      }
      activeGroupId = groupIds.first;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInnerState) => AlertDialog(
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
                              selectedColor: groupColor(groupIds[index]),
                              onSelected: (_) => setInnerState(
                                () => activeGroupId = groupIds[index],
                              ),
                            ),
                          ActionChip(
                            avatar: const Icon(Icons.add, size: 18),
                            label: const Text('新增组'),
                            onPressed: () => setInnerState(() {
                              final id = nextGroupId();
                              groupIds.add(id);
                              activeGroupId = id;
                            }),
                          ),
                          ActionChip(
                            avatar: const Icon(Icons.auto_awesome, size: 18),
                            label: const Text('按双人桌生成 4 人组'),
                            onPressed: () => setInnerState(() {
                              replaceGroups(
                                _buildFourSeatGroupsFromLayout(_layout),
                              );
                            }),
                          ),
                          ActionChip(
                            avatar: const Icon(Icons.delete_outline, size: 18),
                            label: const Text('删除当前组'),
                            onPressed: groupIds.length <= 1
                                ? null
                                : () => setInnerState(() {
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
                          for (var row = 0; row < _layout.rows; row++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                children: [
                                  for (var col = 0; col < _layout.cols; col++)
                                    Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                        ),
                                        child: Builder(
                                          builder: (context) {
                                            final key = '$row-$col';
                                            final disabled =
                                                _isSeatDisabled(row, col);
                                            final groupId = seatToGroup[key];
                                            final label = groupId == null
                                                ? ''
                                                : '第 ${groupIds.indexOf(groupId) + 1} 组';
                                            return InkWell(
                                              onTap: disabled
                                                  ? null
                                                  : () => setInnerState(() {
                                                        if (groupId ==
                                                            activeGroupId) {
                                                          seatToGroup
                                                              .remove(key);
                                                        } else {
                                                          seatToGroup[key] =
                                                              activeGroupId;
                                                        }
                                                      }),
                                              child: Container(
                                                constraints:
                                                    const BoxConstraints(
                                                  minHeight: 48,
                                                ),
                                                alignment: Alignment.center,
                                                decoration: BoxDecoration(
                                                  color: disabled
                                                      ? const Color(0xFFE0E0E0)
                                                      : groupId == null
                                                          ? const Color(
                                                              0xFFFFF8E1)
                                                          : groupColor(groupId),
                                                  border: Border.all(
                                                    color:
                                                        activeGroupId == groupId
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
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => setInnerState(seatToGroup.clear),
              child: const Text('清空'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('保存分组'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true) return;

    final groups = <SeatGroup>[];
    for (final groupId in groupIds) {
      final seats = <SeatPosition>[];
      for (final entry in seatToGroup.entries) {
        if (entry.value != groupId) continue;
        final parts = entry.key.split('-');
        final row = int.tryParse(parts[0]);
        final col = int.tryParse(parts[1]);
        if (row == null || col == null) continue;
        seats.add(SeatPosition(row: row, col: col));
      }
      seats.sort((a, b) {
        final rowCompare = a.row.compareTo(b.row);
        if (rowCompare != 0) return rowCompare;
        return a.col.compareTo(b.col);
      });
      if (seats.isNotEmpty) {
        groups.add(SeatGroup(groupId: groupId, seats: seats));
      }
    }

    setState(() {
      _userDefinedGroups = groups;
    });
  }

  Future<void> _showArrangeConfigDialog() async {
    var groupingMode = _groupingMode;
    var pairingStrategy = _pairingStrategy;
    final rankGapController = TextEditingController(
      text: _rankGapThreshold.toString(),
    );
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setInnerState) => AlertDialog(
            title: const Text('排座方案'),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<GroupingModeType>(
                    initialValue: groupingMode,
                    decoration: const InputDecoration(
                      labelText: '分组模式',
                      border: OutlineInputBorder(),
                    ),
                    items: GroupingModeType.values
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(_groupingModeLabel(value)),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value == null) return;
                      setInnerState(() => groupingMode = value);
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<PairingStrategyType>(
                    initialValue: pairingStrategy,
                    decoration: const InputDecoration(
                      labelText: '搭配策略',
                      border: OutlineInputBorder(),
                    ),
                    items: PairingStrategyType.values
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(_pairingStrategyLabel(value)),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value == null) return;
                      setInnerState(() => pairingStrategy = value);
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
                            _groupingSummary(groupingMode),
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.black54,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () async {
                            await _showGroupEditorDialog();
                            setInnerState(() {});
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
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('保存'),
              ),
            ],
          ),
        ),
      );
      if (confirmed != true) return;
      final parsed = int.tryParse(rankGapController.text.trim());
      if (parsed == null || parsed <= 0) {
        _showSnackBar('请输入有效的名次差阈值。');
        return;
      }
      if (groupingMode == GroupingModeType.userDefinedGroup &&
          _userDefinedGroups.isEmpty) {
        _showSnackBar('已选择自定义分组，请先点击“编辑分组”设置座位组。');
        return;
      }
      setState(() {
        _groupingMode = groupingMode;
        _pairingStrategy = pairingStrategy;
        _rankGapThreshold = parsed;
        _rankGapController.text = parsed.toString();
      });
    } finally {
      rankGapController.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ruleCheck = _currentRuleCheck();
    final seatMarks = _buildSeatMarkMap(ruleCheck);
    final fixedSeatLabels = _buildFixedSeatLabelMap();

    return Scaffold(
      appBar: AppBar(title: const Text('智能排座助手')),
      body: Column(
        children: [
          if (_loading) const LinearProgressIndicator(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      onPressed: _loading ? null : _pickAndImportExcel,
                      icon: const Icon(Icons.upload_file),
                      label: const Text('导入 Excel'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _loading ? null : _resetAllState,
                      icon: const Icon(Icons.refresh),
                      label: const Text('重置'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _loading
                          ? null
                          : () async {
                              if (_editingLayout) {
                                setState(() => _editingLayout = false);
                              } else {
                                await _startEditLayout();
                              }
                            },
                      icon: const Icon(Icons.grid_on),
                      label: Text(_editingLayout ? '完成布局' : '编辑布局'),
                    ),
                    OutlinedButton.icon(
                      onPressed:
                          _students.isEmpty || _editingLayout || _adjustingSeats
                              ? null
                              : () {
                                  setState(() {
                                    _editingFixedSeats = !_editingFixedSeats;
                                    if (_editingFixedSeats) {
                                      _editingLayout = false;
                                      _adjustingSeats = false;
                                      _swapFirstStudentId = null;
                                      _swapSecondStudentId = null;
                                    }
                                  });
                                },
                      icon: const Icon(Icons.push_pin_outlined),
                      label: Text(_editingFixedSeats ? '完成固定座位' : '固定座位'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _students.length < 2 ||
                              _editingLayout ||
                              _editingFixedSeats ||
                              _adjustingSeats
                          ? null
                          : _showAddConstraintDialog,
                      icon: const Icon(Icons.link),
                      label: const Text('添加约束'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _loading ? null : _showArrangeConfigDialog,
                      icon: const Icon(Icons.tune),
                      label: const Text('排座方案'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _loading ? null : _showStudentListDialog,
                      icon: const Icon(Icons.list_alt_outlined),
                      label: const Text('学生列表'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _assignments.isEmpty
                          ? null
                          : () {
                              setState(() {
                                _adjustingSeats = !_adjustingSeats;
                                if (_adjustingSeats) {
                                  _editingLayout = false;
                                  _editingFixedSeats = false;
                                }
                                _swapFirstStudentId = null;
                                _swapSecondStudentId = null;
                              });
                            },
                      icon: const Icon(Icons.swap_horiz),
                      label: Text(_adjustingSeats ? '完成换座' : '手动换座'),
                    ),
                    ElevatedButton.icon(
                      onPressed: _canArrangeSeats ? _arrangeSeats : null,
                      icon: const Icon(Icons.auto_fix_high),
                      label: const Text('自动排座'),
                    ),
                    FilledButton.icon(
                      onPressed: _loading ? null : _showExportOptions,
                      icon: const Icon(Icons.download),
                      label: const Text('导出'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                    '学生人数：${_students.length}    可用座位：${_availableSeatCount(_layout)}    固定座位：${_fixedSeatStudentMap.length}    特殊约束：${_pairConstraints.length}    ${_groupingSummary()}'),
                const SizedBox(height: 12),
                if (_editingLayout)
                  const Card(
                      child: Padding(
                          padding: EdgeInsets.all(12),
                          child: Text('当前处于布局编辑模式，点击座位可切换为可用或不可用。'))),
                if (_editingFixedSeats)
                  const Card(
                      child: Padding(
                          padding: EdgeInsets.all(12),
                          child: Text('当前处于固定座位模式，点击座位可绑定学生。'))),
                if (_adjustingSeats)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        _swapFirstStudentId == null
                            ? '当前处于手动换座模式，请先点击第一位学生。'
                            : (_swapSecondStudentId == null
                                ? '已选择第一位学生：${_studentNameById(_swapFirstStudentId)}，请再点击第二位学生。'
                                : '已选择待换座的两名学生，请点击右侧按钮确认或撤销。'),
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('特殊约束',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        if (_pairConstraints.isEmpty)
                          const Text('当前还没有特殊约束。')
                        else
                          ..._pairConstraints.map(
                            (constraint) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      children: [
                                        Text(
                                            '${_studentNameById(constraint.studentAId)} <-> ${_studentNameById(constraint.studentBId)}'),
                                        Text(
                                          _constraintTypeLabel(constraint.type),
                                          style: const TextStyle(
                                              color: Colors.black54),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: () =>
                                        _removeConstraint(constraint),
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text('座位图',
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600)),
                            ),
                            if (_adjustingSeats && _canUndoLastSwap)
                              TextButton(
                                onPressed: _undoLastSwap,
                                child: const Text('撤销上一步'),
                              ),
                            if (_adjustingSeats)
                              FilledButton.tonal(
                                onPressed:
                                    _canConfirmSwap ? _applyPendingSwap : null,
                                child: const Text('确认换座'),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Screenshot(
                          controller: _screenshotController,
                          child: _SeatGrid(
                            assignments: _assignments,
                            fixedSeatLabels: fixedSeatLabels,
                            layout: _layout,
                            isSeatDisabled: _isSeatDisabled,
                            onSeatTap: _handleSeatTap,
                            seatMarks: seatMarks,
                            selectedStudentIds: {
                              if (_swapFirstStudentId != null)
                                _swapFirstStudentId!,
                              if (_swapSecondStudentId != null)
                                _swapSecondStudentId!,
                            },
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _LegendBox(color: Color(0xFFFFF8E1), label: '可用座位'),
                            _LegendBox(color: Color(0xFFFFE082), label: '固定座位'),
                            _LegendBox(color: Color(0xFFE8F5E9), label: '特殊约束'),
                            _LegendBox(color: Color(0xFFFFE0E0), label: '规则冲突'),
                            _LegendBox(
                                color: Color(0xFFE0E0E0), label: '不可用座位'),
                            _LegendBox(color: Color(0xFFBBDEFB), label: '当前选中'),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                _buildResultDiagnostics(ruleCheck),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendBox extends StatelessWidget {
  const _LegendBox({required this.color, required this.label});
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

class _DiagnosticChip extends StatelessWidget {
  const _DiagnosticChip({required this.label, required this.value});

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

class _DiagnosticSection extends StatelessWidget {
  const _DiagnosticSection({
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

class _DeskMateDiagnostic {
  const _DeskMateDiagnostic({
    required this.first,
    required this.second,
    required this.rankGap,
  });

  final Student first;
  final Student second;
  final int? rankGap;
}

class _GroupDiagnostic {
  const _GroupDiagnostic({
    required this.label,
    required this.students,
    required this.averageRank,
  });

  final String label;
  final List<Student> students;
  final double? averageRank;
}

class _SeatGrid extends StatelessWidget {
  const _SeatGrid({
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
  final Map<String, _SeatMarkType> seatMarks;
  final Set<String> selectedStudentIds;

  @override
  Widget build(BuildContext context) {
    final bySeat = <String, SeatingAssignment>{
      for (final assignment in assignments)
        '${assignment.seat.row}-${assignment.seat.col}': assignment,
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
                      child: _SeatCell(
                        assignment: bySeat['$row-$col'],
                        fixedSeatLabel: fixedSeatLabels['$row-$col'],
                        disabled: isSeatDisabled(row, col),
                        markType: seatMarks['$row-$col'],
                        selected: bySeat['$row-$col'] != null &&
                            selectedStudentIds
                                .contains(bySeat['$row-$col']!.student.id),
                        onTap: () => onSeatTap(row, col),
                      ),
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
  const _SeatCell(
      {required this.assignment,
      required this.fixedSeatLabel,
      required this.disabled,
      required this.markType,
      required this.selected,
      required this.onTap});
  final SeatingAssignment? assignment;
  final String? fixedSeatLabel;
  final bool disabled;
  final _SeatMarkType? markType;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    Color background = const Color(0xFFFFF8E1);
    if (disabled) {
      background = const Color(0xFFE0E0E0);
    } else if (selected) {
      background = const Color(0xFFBBDEFB);
    } else if (markType == _SeatMarkType.warning) {
      background = const Color(0xFFFFE0E0);
    } else if (markType == _SeatMarkType.special) {
      background = const Color(0xFFE8F5E9);
    } else if (markType == _SeatMarkType.fixed) {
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
