import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Picks one clinic-sheet image and returns its bytes, or null when the
/// user cancels. Abstracted behind a provider so widget tests can supply
/// their own picker instead of a platform dialog.
typedef SheetImagePicker = Future<Uint8List?> Function();

/// The production picker (native file dialog, PNG/JPEG only).
final sheetImagePickerProvider =
    Provider<SheetImagePicker>((ref) => pickSheetImageFile);

/// Opens the platform file dialog restricted to PNG/JPEG images and reads
/// the chosen file's bytes (transparency is preserved for PNG).
Future<Uint8List?> pickSheetImageFile() async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['png', 'jpg', 'jpeg'],
    withData: true,
  );
  if (result == null || result.files.isEmpty) return null;
  return result.files.single.bytes;
}
