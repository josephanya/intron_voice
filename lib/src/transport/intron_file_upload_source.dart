import 'dart:typed_data';

/// Supplies file bytes for multipart uploads without forcing file-system access.
abstract interface class IntronFileUploadSource {
  /// File name sent to the API.
  String get fileName;

  /// Byte length of the upload source, when known.
  int? get length;

  /// Opens a stream of file bytes.
  Stream<Uint8List> openRead();
}
