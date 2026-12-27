import 'dart:convert';

import 'package:bitwindow/utils/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:sail_ui/sail_ui.dart';

/// Saves [rows], a header and the activity under it, as a CSV file the user picks. The suggested file name starts with [name].
Future<void> saveActivityCsv(BuildContext context, {required String name, required List<List<String>> rows}) async {
  if (rows.length < 2) {
    showSailToast(context, 'No activity to export');
    return;
  }
  final result = await FilePicker.saveFile(
    dialogTitle: 'Export Activity to CSV',
    fileName: '$name-${DateFormat('yyyy-MM-dd').format(DateTime.now())}.csv',
    bytes: Uint8List.fromList(utf8.encode(encodeCsv(rows))),
  );
  if (result != null && context.mounted) {
    showSailToast(context, 'Activity exported to ${result.toFilePath()}');
  }
}
