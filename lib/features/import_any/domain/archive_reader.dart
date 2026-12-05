import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// One file found inside an import. Nothing here ever touches the disk, so a
/// hostile entry name (`../../x`) is only a label.
class ImportFile {
  final String name;
  final Uint8List bytes;
  const ImportFile(this.name, this.bytes);

  String get lowerName => name.toLowerCase();
  String get baseName => name.split(RegExp(r'[/\\]')).last;

  /// UTF-8 text, tolerating a bad byte rather than failing the whole file.
  String get text => utf8.decode(bytes, allowMalformed: true);
}

class ArchiveReadException implements Exception {
  final String message;
  const ArchiveReadException(this.message);
  @override
  String toString() => message;
}

/// Opens whatever the user picked — zip, tar, tar.gz / tgz, a lone .gz, or a
/// single CSV / JSON / XML — and returns the files inside.
class ArchiveReader {
  /// A ceiling on what one import may expand to, so a zip bomb is refused
  /// instead of filling the phone's memory.
  static const maxTotalBytes = 400 * 1024 * 1024;

  static List<ImportFile> read(String fileName, Uint8List bytes) {
    if (bytes.isEmpty) throw const ArchiveReadException('The file is empty.');
    try {
      return _read(fileName, bytes, 0);
    } on ArchiveReadException {
      rethrow;
    } catch (e) {
      throw ArchiveReadException('Could not open $fileName: $e');
    }
  }

  static List<ImportFile> _read(String fileName, Uint8List bytes, int depth) {
    if (_isZip(bytes)) {
      final files = _fromArchive(ZipDecoder().decodeBytes(bytes));
      return _guard(files);
    }
    if (_isGzip(bytes)) {
      if (depth > 0) {
        throw const ArchiveReadException('Nested gzip is not supported.');
      }
      final inner = Uint8List.fromList(GZipDecoder().decodeBytes(bytes));
      final lower = fileName.toLowerCase();
      final innerName = lower.endsWith('.tgz')
          ? '${fileName.substring(0, fileName.length - 4)}.tar'
          : lower.endsWith('.gz')
          ? fileName.substring(0, fileName.length - 3)
          : fileName;
      return _read(innerName, inner, depth + 1);
    }
    // Old v7 tars have no "ustar" magic, so a .tar name counts too.
    if (_isTar(bytes) || fileName.toLowerCase().endsWith('.tar')) {
      return _guard(_fromArchive(TarDecoder().decodeBytes(bytes)));
    }
    return [ImportFile(fileName, bytes)];
  }

  static bool _isZip(Uint8List b) =>
      b.length > 3 && b[0] == 0x50 && b[1] == 0x4b && b[2] == 3 && b[3] == 4;

  static bool _isGzip(Uint8List b) =>
      b.length > 2 && b[0] == 0x1f && b[1] == 0x8b;

  static bool _isTar(Uint8List b) =>
      b.length > 262 && ascii.decode(b.sublist(257, 262)) == 'ustar';

  static List<ImportFile> _fromArchive(Archive archive) => [
    for (final f in archive.files)
      if (f.isFile &&
          !f.name.startsWith('__MACOSX/') &&
          !f.name.split('/').last.startsWith('._'))
        ImportFile(f.name, Uint8List.fromList(f.content as List<int>)),
  ];

  static List<ImportFile> _guard(List<ImportFile> files) {
    var total = 0;
    for (final f in files) {
      total += f.bytes.length;
      if (total > maxTotalBytes) {
        throw const ArchiveReadException(
          'The archive expands to more than 400 MB, which is too large.',
        );
      }
    }
    if (files.isEmpty) {
      throw const ArchiveReadException('The archive has no files in it.');
    }
    return files;
  }
}
