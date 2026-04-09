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

  final Map<String, String> _fixedSeatStudentMap = <String, String>{};
  final List<StudentPairConstraint> _pairConstraints =
      <StudentPairConstraint>[];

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
      });
      _showSnackBar(
        students.isEmpty
            ? '\u5bfc\u5165\u5b8c\u6210\uff0c\u4f46\u6ca1\u6709\u8bc6\u522b\u5230\u6709\u6548\u5b66\u751f\u6570\u636e\u3002'
            : '\u5bfc\u5165\u6210\u529f\uff0c\u5171\u5bfc\u5165 ${students.length} \u540d\u5b66\u751f\u3002',
      );
    } on ExcelImportException catch (e) {
      _showSnackBar(e.message);
    } catch (e) {
      _showSnackBar('\u5bfc\u5165\u5931\u8d25\uff1a$e');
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
          title: const Text('\u6559\u5ba4\u5e03\u5c40'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: rowController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '\u884c\u6570'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: colController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '\u5217\u6570'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('\u53d6\u6d88'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('\u4fdd\u5b58'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;

      final rows = int.tryParse(rowController.text.trim());
      final cols = int.tryParse(colController.text.trim());
      if (rows == null || cols == null || rows <= 0 || cols <= 0) {
        _showSnackBar(
            '\u8bf7\u8f93\u5165\u6709\u6548\u7684\u884c\u6570\u548c\u5217\u6570\u3002');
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
      _showSnackBar('\u8bf7\u5148\u5bfc\u5165\u5b66\u751f\u6570\u636e\u3002');
      return;
    }
    if (!_layoutConfigured) {
      _showSnackBar(
          '\u8bf7\u5148\u5b8c\u6210\u6559\u5ba4\u5e03\u5c40\u540e\u518d\u81ea\u52a8\u6392\u5ea7\u3002');
      return;
    }
    if (_editingLayout || _editingFixedSeats || _adjustingSeats) {
      _showSnackBar(
          '\u8bf7\u5148\u7ed3\u675f\u5f53\u524d\u7f16\u8f91\u6a21\u5f0f\u540e\u518d\u81ea\u52a8\u6392\u5ea7\u3002');
      return;
    }
    final available = _availableSeatCount(_layout);
    if (_students.length > available) {
      _showSnackBar(
          '\u53ef\u7528\u5ea7\u4f4d\u4e0d\u8db3\uff1a\u5f53\u524d\u6709 ${_students.length} \u540d\u5b66\u751f\uff0c\u4ec5\u6709 $available \u4e2a\u53ef\u7528\u5ea7\u4f4d\u3002');
      return;
    }

    final assignments = _arranger.arrange(
      students: _students,
      layout: _layout,
      fixedSeatStudentMap: _fixedSeatStudentMap,
      pairConstraints: _pairConstraints,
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
      await _showAutoDismissNotice(
          '\u89c4\u5219\u63d0\u9192', unmet.take(2).toList());
    }
  }

  Future<bool> _confirmExportIfNeeded(String exportTarget) async {
    final warnings = <String>[];
    if (_assignments.isEmpty) {
      warnings.add(
          '\u5f53\u524d\u8fd8\u6ca1\u6709\u6392\u5ea7\u7ed3\u679c\uff0c\u5bfc\u51fa\u5185\u5bb9\u53ef\u80fd\u4e3a\u7a7a\u3002');
    }
    final unassigned = _students.length - _assignments.length;
    if (unassigned > 0) {
      warnings.add(
          '\u4ecd\u6709 $unassigned \u540d\u5b66\u751f\u5c1a\u672a\u5b89\u6392\u5ea7\u4f4d\u3002');
    }
    if (_assignments.isNotEmpty) {
      warnings.addAll(_buildUnmetRuleMessages(_currentRuleCheck()));
    }
    if (_editingLayout || _editingFixedSeats || _adjustingSeats) {
      warnings.add(
          '\u5f53\u524d\u4ecd\u5904\u4e8e\u7f16\u8f91\u6a21\u5f0f\uff0c\u5bfc\u51fa\u7ed3\u679c\u53ef\u80fd\u4e0d\u662f\u6700\u7ec8\u7248\u672c\u3002');
    }
    if (warnings.isEmpty) return true;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('\u5bfc\u51fa\u63d0\u9192'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  '\u5bfc\u51fa$exportTarget\u524d\uff0c\u8bf7\u786e\u8ba4\u4ee5\u4e0b\u5185\u5bb9\uff1a'),
              const SizedBox(height: 8),
              ...warnings.map((w) => Text('- $w')),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('\u53d6\u6d88'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('\u7ee7\u7eed\u5bfc\u51fa'),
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
              title: const Text('\u5bfc\u51fa\u56fe\u7247'),
              onTap: () async {
                Navigator.of(context).pop();
                final confirmed = await _confirmExportIfNeeded('\u56fe\u7247');
                if (!confirmed) return;
                await _exportAsImage();
              },
            ),
            ListTile(
              leading: const Icon(Icons.table_chart_outlined),
              title: const Text('\u5bfc\u51fa CSV'),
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
      if (bytes == null) throw Exception('\u622a\u56fe\u5931\u8d25');
      final name = 'seat_map_${DateTime.now().millisecondsSinceEpoch}';
      final result = await ImageGallerySaverPlus.saveImage(bytes,
          quality: 100, name: name);
      final ok = (result['isSuccess'] == true) || (result['isSuccess'] == 1);
      if (!ok) throw Exception('\u4fdd\u5b58\u5931\u8d25\uff1a$result');
      if (!mounted) return;
      await _showExportSuccessDialog(
        title: '\u56fe\u7247\u5df2\u5bfc\u51fa',
        filePath: '\u5df2\u4fdd\u5b58\u5230\u76f8\u518c\uff1a$name',
      );
    } catch (e) {
      _showSnackBar('\u56fe\u7247\u5bfc\u51fa\u5931\u8d25\uff1a$e');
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
      if (savePath == null) throw Exception('\u5df2\u53d6\u6d88\u4fdd\u5b58');
      if (!mounted) return;
      await _showExportSuccessDialog(
          title: 'CSV \u5df2\u5bfc\u51fa', filePath: savePath);
    } catch (e) {
      _showSnackBar('CSV \u5bfc\u51fa\u5931\u8d25\uff1a$e');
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
            child: const Text('\u786e\u5b9a'),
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
      _showSnackBar(
          '\u4e0d\u53ef\u7528\u5ea7\u4f4d\u4e0d\u80fd\u8bbe\u7f6e\u56fa\u5b9a\u5ea7\u4f4d\u3002');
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
        title: Text(
            '\u56fa\u5b9a\u5ea7\u4f4d\uff08\u7b2c ${row + 1} \u884c\uff0c\u7b2c ${col + 1} \u5217\uff09'),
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
                title: const Text('\u6e05\u9664\u56fa\u5b9a\u5ea7\u4f4d'),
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
            child: const Text('\u53d6\u6d88'),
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
      _showSnackBar(
          '\u81f3\u5c11\u9700\u8981\u4e24\u540d\u5b66\u751f\u624d\u80fd\u6dfb\u52a0\u7279\u6b8a\u7ea6\u675f\u3002');
      return;
    }
    String? studentAId = _students.first.id;
    String? studentBId = _students[1].id;
    PairConstraintType type = PairConstraintType.mustAdjacent;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInnerState) => AlertDialog(
          title: const Text('\u6dfb\u52a0\u7279\u6b8a\u7ea6\u675f'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: studentAId,
                decoration: const InputDecoration(labelText: '\u5b66\u751f A'),
                items: _students
                    .map((student) => DropdownMenuItem<String>(
                        value: student.id, child: Text(student.name)))
                    .toList(),
                onChanged: (value) => setInnerState(() => studentAId = value),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: studentBId,
                decoration: const InputDecoration(labelText: '\u5b66\u751f B'),
                items: _students
                    .map((student) => DropdownMenuItem<String>(
                        value: student.id, child: Text(student.name)))
                    .toList(),
                onChanged: (value) => setInnerState(() => studentBId = value),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<PairConstraintType>(
                initialValue: type,
                decoration: const InputDecoration(
                    labelText: '\u7ea6\u675f\u7c7b\u578b'),
                items: const [
                  DropdownMenuItem(
                      value: PairConstraintType.mustAdjacent,
                      child: Text('\u5fc5\u987b\u76f8\u90bb')),
                  DropdownMenuItem(
                      value: PairConstraintType.cannotAdjacent,
                      child: Text('\u4e0d\u80fd\u76f8\u90bb')),
                ],
                onChanged: (value) {
                  if (value != null) setInnerState(() => type = value);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('\u53d6\u6d88'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('\u6dfb\u52a0'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || studentAId == null || studentBId == null) return;
    if (studentAId == studentBId) {
      _showSnackBar(
          '\u7279\u6b8a\u7ea6\u675f\u5fc5\u987b\u9009\u62e9\u4e24\u540d\u4e0d\u540c\u7684\u5b66\u751f\u3002');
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
      _showSnackBar('\u8be5\u7279\u6b8a\u7ea6\u675f\u5df2\u5b58\u5728\u3002');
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
      _showSnackBar(
          '\u8be5\u5ea7\u4f4d\u4e0a\u6ca1\u6709\u5b66\u751f\uff0c\u65e0\u6cd5\u6362\u5ea7\u3002');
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
      _showSnackBar(
          '\u56fa\u5b9a\u5ea7\u4f4d\u4e0d\u80fd\u53c2\u4e0e\u624b\u52a8\u6362\u5ea7\u3002');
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
      final summary = _buildUnmetRuleMessages(ruleCheck).take(2).join('\uff1b');
      _showSnackBar(
          '\u6362\u5ea7\u540e\u4f1a\u7834\u574f\u5f53\u524d\u89c4\u5219\uff1a$summary');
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
    return _studentById(id)?.name ?? '\u672a\u77e5\u5b66\u751f';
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
            '\u56fa\u5b9a\u5ea7\u4f4d\u672a\u6ee1\u8db3\uff1a${_studentNameById(status.expectedStudentId)} \u4e0d\u5728\u5ea7\u4f4d ${status.seatKey}');
      }
    }
    for (final status in ruleCheck.pairConstraintStatuses) {
      if (status.isSatisfied) continue;
      final aName = _studentNameById(status.constraint.studentAId);
      final bName = _studentNameById(status.constraint.studentBId);
      if (status.studentASeat == null || status.studentBSeat == null) {
        messages.add(
            '\u7279\u6b8a\u7ea6\u675f\u672a\u6ee1\u8db3\uff1a$aName \u548c $bName \u672a\u5168\u90e8\u5b89\u6392\u5230\u5ea7\u4f4d');
      } else if (status.constraint.type == PairConstraintType.mustAdjacent) {
        messages.add(
            '\u5fc5\u987b\u76f8\u90bb\u672a\u6ee1\u8db3\uff1a$aName \u548c $bName \u6ca1\u6709\u76f8\u90bb');
      } else if (status.relation == SeatRelation.deskMate) {
        messages.add(
            '\u4e0d\u80fd\u76f8\u90bb\u672a\u6ee1\u8db3\uff1a$aName \u548c $bName \u6210\u4e3a\u540c\u684c');
      } else if (status.relation == SeatRelation.frontBack) {
        messages.add(
            '\u4e0d\u80fd\u76f8\u90bb\u672a\u6ee1\u8db3\uff1a$aName \u548c $bName \u6210\u4e3a\u524d\u540e\u6392');
      } else {
        messages.add(
            '\u4e0d\u80fd\u76f8\u90bb\u672a\u6ee1\u8db3\uff1a$aName \u548c $bName \u4f4d\u7f6e\u8fc7\u8fd1');
      }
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
    final totalText = _scoreText(
        student, const ['\u603b\u5206', '\u603b\u6210\u7ee9', '\u603b\u8ba1']);
    final chineseText =
        _scoreText(student, const ['\u8bed\u6587', '\u8bed\u6587\u6210\u7ee9']);
    final mathText =
        _scoreText(student, const ['\u6570\u5b66', '\u6570\u5b66\u6210\u7ee9']);
    final englishText = _scoreText(student, const [
      '\u5916\u8bed',
      '\u82f1\u8bed',
      '\u82f1\u6587',
      '\u82f1\u8bed\u6210\u7ee9'
    ]);
    return '${student.name} / \u6392\u540d\uff1a$rankText / \u603b\u5206\uff1a$totalText / \u8bed\u6587\uff1a$chineseText / \u6570\u5b66\uff1a$mathText / \u5916\u8bed\uff1a$englishText';
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final ruleCheck = _currentRuleCheck();
    final seatMarks = _buildSeatMarkMap(ruleCheck);
    final fixedSeatLabels = _buildFixedSeatLabelMap();

    return Scaffold(
      appBar: AppBar(title: const Text('\u667a\u80fd\u6392\u5ea7\u52a9\u624b')),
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
                      label: const Text('\u5bfc\u5165 Excel'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _loading ? null : _resetAllState,
                      icon: const Icon(Icons.refresh),
                      label: const Text('\u91cd\u7f6e'),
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
                      label: Text(_editingLayout
                          ? '\u5b8c\u6210\u5e03\u5c40'
                          : '\u7f16\u8f91\u5e03\u5c40'),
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
                      label: Text(_editingFixedSeats
                          ? '\u5b8c\u6210\u56fa\u5b9a\u5ea7\u4f4d'
                          : '\u56fa\u5b9a\u5ea7\u4f4d'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _students.length < 2 ||
                              _editingLayout ||
                              _editingFixedSeats ||
                              _adjustingSeats
                          ? null
                          : _showAddConstraintDialog,
                      icon: const Icon(Icons.link),
                      label: const Text('\u6dfb\u52a0\u7ea6\u675f'),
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
                      label: Text(_adjustingSeats
                          ? '\u5b8c\u6210\u6362\u5ea7'
                          : '\u624b\u52a8\u6362\u5ea7'),
                    ),
                    ElevatedButton.icon(
                      onPressed: _canArrangeSeats ? _arrangeSeats : null,
                      icon: const Icon(Icons.auto_fix_high),
                      label: const Text('\u81ea\u52a8\u6392\u5ea7'),
                    ),
                    FilledButton.icon(
                      onPressed: _loading ? null : _showExportOptions,
                      icon: const Icon(Icons.download),
                      label: const Text('\u5bfc\u51fa'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                    '\u5b66\u751f\u4eba\u6570\uff1a${_students.length}    \u53ef\u7528\u5ea7\u4f4d\uff1a${_availableSeatCount(_layout)}    \u56fa\u5b9a\u5ea7\u4f4d\uff1a${_fixedSeatStudentMap.length}    \u7279\u6b8a\u7ea6\u675f\uff1a${_pairConstraints.length}'),
                const SizedBox(height: 12),
                if (_editingLayout)
                  const Card(
                      child: Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                              '\u5f53\u524d\u5904\u4e8e\u5e03\u5c40\u7f16\u8f91\u6a21\u5f0f\uff0c\u70b9\u51fb\u5ea7\u4f4d\u53ef\u5207\u6362\u4e3a\u53ef\u7528\u6216\u4e0d\u53ef\u7528\u3002'))),
                if (_editingFixedSeats)
                  const Card(
                      child: Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                              '\u5f53\u524d\u5904\u4e8e\u56fa\u5b9a\u5ea7\u4f4d\u6a21\u5f0f\uff0c\u70b9\u51fb\u5ea7\u4f4d\u53ef\u7ed1\u5b9a\u5b66\u751f\u3002'))),
                if (_adjustingSeats)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        _swapFirstStudentId == null
                            ? '\u5f53\u524d\u5904\u4e8e\u624b\u52a8\u6362\u5ea7\u6a21\u5f0f\uff0c\u8bf7\u5148\u70b9\u51fb\u7b2c\u4e00\u4f4d\u5b66\u751f\u3002'
                            : (_swapSecondStudentId == null
                                ? '\u5df2\u9009\u62e9\u7b2c\u4e00\u4f4d\u5b66\u751f\uff1a${_studentNameById(_swapFirstStudentId)}\uff0c\u8bf7\u518d\u70b9\u51fb\u7b2c\u4e8c\u4f4d\u5b66\u751f\u3002'
                                : '\u5df2\u9009\u62e9\u5f85\u6362\u5ea7\u7684\u4e24\u540d\u5b66\u751f\uff0c\u8bf7\u70b9\u51fb\u53f3\u4fa7\u6309\u94ae\u786e\u8ba4\u6216\u64a4\u9500\u3002'),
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
                        const Text('\u5b66\u751f\u5217\u8868',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        if (_students.isEmpty)
                          const Text(
                              '\u6682\u672a\u5bfc\u5165\u5b66\u751f\u6570\u636e\u3002')
                        else ...[
                          const DefaultTextStyle(
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Colors.black54),
                            child: Padding(
                              padding: EdgeInsets.only(bottom: 8),
                              child: Text(
                                  '\u59d3\u540d / \u6392\u540d / \u603b\u5206 / \u8bed\u6587 / \u6570\u5b66 / \u5916\u8bed'),
                            ),
                          ),
                          SizedBox(
                            height: 156,
                            child: ListView.separated(
                              itemCount: _students.length,
                              separatorBuilder: (_, __) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, index) {
                                final student = _students[index];
                                return Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8),
                                  child: Text(_studentSummary(student)),
                                );
                              },
                            ),
                          ),
                        ],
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
                        const Text('\u7279\u6b8a\u7ea6\u675f',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        if (_pairConstraints.isEmpty)
                          const Text(
                              '\u5f53\u524d\u8fd8\u6ca1\u6709\u7279\u6b8a\u7ea6\u675f\u3002')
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
                                          constraint.type ==
                                                  PairConstraintType
                                                      .mustAdjacent
                                              ? '\u5fc5\u987b\u76f8\u90bb'
                                              : '\u4e0d\u80fd\u76f8\u90bb',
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
                              child: Text('\u5ea7\u4f4d\u56fe',
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600)),
                            ),
                            if (_adjustingSeats && _canUndoLastSwap)
                              TextButton(
                                onPressed: _undoLastSwap,
                                child: const Text(
                                    '\u64a4\u9500\u4e0a\u4e00\u6b65'),
                              ),
                            if (_adjustingSeats)
                              FilledButton.tonal(
                                onPressed:
                                    _canConfirmSwap ? _applyPendingSwap : null,
                                child: const Text('\u786e\u8ba4\u6362\u5ea7'),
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
                            _LegendBox(
                                color: Color(0xFFFFF8E1),
                                label: '\u53ef\u7528\u5ea7\u4f4d'),
                            _LegendBox(
                                color: Color(0xFFFFE082),
                                label: '\u56fa\u5b9a\u5ea7\u4f4d'),
                            _LegendBox(
                                color: Color(0xFFE8F5E9),
                                label: '\u7279\u6b8a\u7ea6\u675f'),
                            _LegendBox(
                                color: Color(0xFFFFE0E0),
                                label: '\u89c4\u5219\u51b2\u7a81'),
                            _LegendBox(
                                color: Color(0xFFE0E0E0),
                                label: '\u4e0d\u53ef\u7528\u5ea7\u4f4d'),
                            _LegendBox(
                                color: Color(0xFFBBDEFB),
                                label: '\u5f53\u524d\u9009\u4e2d'),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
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
