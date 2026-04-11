import 'dart:io';

import 'package:excel/excel.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:image_gallery_saver_plus/image_gallery_saver_plus.dart';
import 'package:screenshot/screenshot.dart';

import '../algorithm/core/seat_utils.dart';
import '../models/student_models.dart';

class SeatExportService {
  const SeatExportService();

  Future<String> exportAsImage(
      ScreenshotController screenshotController) async {
    final bytes = await screenshotController.capture(pixelRatio: 2);
    if (bytes == null) {
      throw Exception('截图失败');
    }
    final name = 'seat_map_${DateTime.now().millisecondsSinceEpoch}';
    final result = await ImageGallerySaverPlus.saveImage(
      bytes,
      quality: 100,
      name: name,
    );
    final ok = (result['isSuccess'] == true) || (result['isSuccess'] == 1);
    if (!ok) {
      throw Exception('保存图片失败：$result');
    }
    return '图库/$name';
  }

  Future<String?> exportAsXlsx({
    required List<SeatingAssignment> assignments,
    required ClassroomLayout layout,
  }) async {
    final file = await _writeBinaryFile(
      bytes: buildSeatXlsxBytes(assignments: assignments, layout: layout),
      fileName:
          'seat_arrangement_${DateTime.now().millisecondsSinceEpoch}.xlsx',
    );
    final savePath = await FlutterFileDialog.saveFile(
      params: SaveFileDialogParams(
        sourceFilePath: file.path,
        fileName: file.uri.pathSegments.last,
      ),
    );
    if (savePath == null) {
      return null;
    }
    return savePath;
  }

  Future<File> _writeBinaryFile({
    required List<int> bytes,
    required String fileName,
  }) async {
    final dir = Directory('${Directory.systemTemp.path}/seat_planner_exports');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }
}

List<int> buildSeatXlsxBytes({
  required List<SeatingAssignment> assignments,
  required ClassroomLayout layout,
}) {
  final excel = Excel.createExcel();
  final sheet = excel['座位表'];
  final rows = buildSeatGridRows(assignments: assignments, layout: layout);
  for (final row in rows) {
    sheet.appendRow(row.map((cell) => TextCellValue(cell)).toList());
  }
  final bytes = excel.encode();
  if (bytes == null) {
    throw Exception('生成 XLSX 失败');
  }
  return bytes;
}

List<List<String>> buildSeatGridRows({
  required List<SeatingAssignment> assignments,
  required ClassroomLayout layout,
}) {
  final bySeat = <String, String>{
    for (final a in assignments) seatKey(a.seat): a.student.name,
  };
  return [
    for (var row = 0; row < layout.rows; row++)
      [
        for (var col = 0; col < layout.cols; col++)
          _isSeatDisabled(layout, row, col)
              ? ''
              : (bySeat[seatKey(SeatPosition(row: row, col: col))] ?? ''),
      ],
  ];
}

bool _isSeatDisabled(ClassroomLayout layout, int row, int col) {
  return layout.disabledSeats.any((seat) => seat.row == row && seat.col == col);
}
