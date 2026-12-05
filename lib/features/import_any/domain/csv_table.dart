/// A parsed delimited text file: a header row and the rows under it.
///
/// Unlike `CsvRowParser.splitRow`, this reads quoted fields that span lines
/// and sniffs the delimiter, because the files other apps export are not ours
/// to shape (`;` in many European locales, tabs from spreadsheets).
class CsvTable {
  final List<String> headers;
  final List<List<String>> rows;
  const CsvTable(this.headers, this.rows);

  /// Null when [text] has no header row.
  static CsvTable? tryParse(String text) {
    var t = text;
    if (t.startsWith('\uFEFF')) t = t.substring(1);
    if (t.trim().isEmpty) return null;
    final delimiter = _sniff(t);
    final all = _rows(t, delimiter);
    if (all.isEmpty) return null;
    final headers = all.first.map((h) => h.trim()).toList();
    if (headers.every((h) => h.isEmpty)) return null;
    final rows = all.skip(1).where((r) => r.any((c) => c.trim().isNotEmpty));
    return CsvTable(headers, rows.toList());
  }

  static String _sniff(String t) {
    final firstLine = t.split(RegExp(r'\r?\n')).first;
    var best = ',';
    var bestCount = 0;
    for (final d in [',', ';', '\t']) {
      var inQuotes = false;
      var n = 0;
      for (final ch in firstLine.split('')) {
        if (ch == '"') inQuotes = !inQuotes;
        if (ch == d && !inQuotes) n++;
      }
      if (n > bestCount) {
        best = d;
        bestCount = n;
      }
    }
    return best;
  }

  static List<List<String>> _rows(String t, String d) {
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < t.length; i++) {
      final ch = t[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < t.length && t[i + 1] == '"') {
            cell.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          cell.write(ch);
        }
      } else if (ch == '"') {
        inQuotes = true;
      } else if (ch == d) {
        row.add(cell.toString());
        cell.clear();
      } else if (ch == '\n' || ch == '\r') {
        if (ch == '\r' && i + 1 < t.length && t[i + 1] == '\n') i++;
        row.add(cell.toString());
        cell.clear();
        rows.add(row);
        row = <String>[];
      } else {
        cell.write(ch);
      }
    }
    if (cell.isNotEmpty || row.isNotEmpty) {
      row.add(cell.toString());
      rows.add(row);
    }
    return rows;
  }

  /// `Energy (kcal)` -> `energykcal`: lower-case letters and digits only.
  static String normalise(String header) =>
      header.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  /// Index of the first header that equals one of [aliases] once normalised,
  /// then of the first that starts with one. -1 when none does.
  int indexOf(List<String> aliases) {
    final norm = headers.map(normalise).toList();
    for (final a in aliases) {
      final i = norm.indexOf(normalise(a));
      if (i >= 0) return i;
    }
    for (final a in aliases) {
      final key = normalise(a);
      final i = norm.indexWhere((h) => h.startsWith(key));
      if (i >= 0) return i;
    }
    return -1;
  }

  bool hasAny(List<String> aliases) => indexOf(aliases) >= 0;

  String cell(List<String> row, int index) =>
      index >= 0 && index < row.length ? row[index].trim() : '';
}

/// Number and date reading shared by the CSV importers.
class CellParse {
  /// `1,234.5`, `1234,5`, `12 g`, `` -> value or null. Unknown stays null.
  static double? number(String? raw) {
    if (raw == null) return null;
    var s = raw.trim();
    if (s.isEmpty || s == '-' || s.toLowerCase() == 'null') return null;
    s = s.replaceAll(RegExp(r'[^0-9,.\-]'), '');
    if (s.isEmpty) return null;
    if (s.contains(',') && s.contains('.')) {
      s = s.lastIndexOf(',') > s.lastIndexOf('.')
          ? s.replaceAll('.', '').replaceAll(',', '.')
          : s.replaceAll(',', '');
    } else if (s.contains(',')) {
      s = RegExp(r',\d{3}$').hasMatch(s) && !s.startsWith('0,')
          ? s.replaceAll(',', '')
          : s.replaceAll(',', '.');
    }
    final v = double.tryParse(s);
    return v != null && v.isFinite ? v : null;
  }

  /// A calendar date from ISO (`2024-03-01`, with or without a time) or a
  /// slash/dot date. For `a/b/yyyy` the larger-than-12 part decides which is
  /// the day; if both are 12 or less it reads month first (US order), which
  /// is what MyFitnessPal writes. The column-mapping screen is the way out for
  /// a file that disagrees.
  static DateTime? date(String? raw) {
    final s = (raw ?? '').trim();
    if (s.isEmpty) return null;
    final iso = RegExp(
      r'^(\d{4})-(\d{1,2})-(\d{1,2})(?:[T ](\d{1,2}):(\d{2})(?::(\d{2}))?)?',
    ).firstMatch(s);
    if (iso != null) {
      return DateTime(
        int.parse(iso.group(1)!),
        int.parse(iso.group(2)!),
        int.parse(iso.group(3)!),
        int.tryParse(iso.group(4) ?? '') ?? 0,
        int.tryParse(iso.group(5) ?? '') ?? 0,
        int.tryParse(iso.group(6) ?? '') ?? 0,
      );
    }
    final sl = RegExp(r'^(\d{1,2})[/.](\d{1,2})[/.](\d{4})').firstMatch(s);
    if (sl != null) {
      final a = int.parse(sl.group(1)!);
      final b = int.parse(sl.group(2)!);
      final y = int.parse(sl.group(3)!);
      final dayFirst = a > 12 || s.contains('.');
      final day = dayFirst ? a : b;
      final month = dayFirst ? b : a;
      if (month < 1 || month > 12 || day < 1 || day > 31) return null;
      return DateTime(y, month, day);
    }
    return null;
  }

  /// `8:33 AM`, `20:15`, `08:15:00` -> (hour, minute), or null.
  static (int, int)? time(String? raw) {
    final m = RegExp(
      r'(\d{1,2}):(\d{2})(?::\d{2})?\s*([AaPp][Mm])?',
    ).firstMatch(raw ?? '');
    if (m == null) return null;
    var h = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    final ap = m.group(3)?.toLowerCase();
    if (ap == 'pm' && h < 12) h += 12;
    if (ap == 'am' && h == 12) h = 0;
    if (h > 23 || min > 59) return null;
    return (h, min);
  }
}
