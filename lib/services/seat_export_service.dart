import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:image_gallery_saver_plus/image_gallery_saver_plus.dart';
import 'package:screenshot/screenshot.dart';

import '../algorithm/core/seat_utils.dart';
import '../models/student_models.dart';

class SeatExportService {
  const SeatExportService();

  Future<String> exportAsImage(
      ScreenshotController screenshotController) async {
    final Uint8List? bytes = await screenshotController.capture(pixelRatio: 2);
    if (bytes == null) throw Exception('截图失败');
    final name = 'seat_map_${DateTime.now().millisecondsSinceEpoch}';
    final result =
        await ImageGallerySaverPlus.saveImage(bytes, quality: 100, name: name);
    final ok = (result['isSuccess'] == true) || (result['isSuccess'] == 1);
    if (!ok) throw Exception('保存失败：$result');
    return '已保存到相册：$name';
  }

  Future<String?> exportAsCsv({
    required List<SeatingAssignment> assignments,
    required ClassroomLayout layout,
  }) async {
    final file = await _writeTextFile(
      text: buildSeatCsv(assignments: assignments, layout: layout),
      fileName: 'seat_arrangement_${DateTime.now().millisecondsSinceEpoch}.csv',
    );
    final savePath = await FlutterFileDialog.saveFile(
      params: SaveFileDialogParams(
        sourceFilePath: file.path,
        fileName: file.uri.pathSegments.last,
      ),
    );
    if (savePath == null) return null;
    return savePath;
  }

  Future<File> _writeTextFile({
    required String text,
    required String fileName,
  }) async {
    final dir = Directory('${Directory.systemTemp.path}/seat_planner_exports');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final file = File('${dir.path}/$fileName');
    await file.writeAsString(text, flush: true);
    return file;
  }
}

String buildSeatCsv({
  required List<SeatingAssignment> assignments,
  required ClassroomLayout layout,
}) {
  final bySeat = <String, String>{
    for (final a in assignments) seatKey(a.seat): a.student.name,
  };
  final buffer = StringBuffer('\uFEFF');
  for (var row = 0; row < layout.rows; row++) {
    final cells = <String>[];
    for (var col = 0; col < layout.cols; col++) {
      final disabled = _isSeatDisabled(layout, row, col);
      final key = seatKey(SeatPosition(row: row, col: col));
      final name = disabled ? '' : (bySeat[key] ?? '');
      cells.add(_csvEscape(name));
    }
    buffer.writeln(cells.join(','));
  }
  return buffer.toString();
}

bool _isSeatDisabled(ClassroomLayout layout, int row, int col) {
  return layout.disabledSeats.any((seat) => seat.row == row && seat.col == col);
}

String _csvEscape(String value) {
  if (value.contains(',') || value.contains('"') || value.contains('\n')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}
