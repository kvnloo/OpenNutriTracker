/// Pulls the one YouTube video out of whatever the share sheet sent: a bare
/// link, "Title https://youtu.be/ID", a watch URL, a short or a mobile URL.
/// Anything else is not a recipe link and goes nowhere (a shared sentence is
/// never silently turned into a diary row; typed words use the log screen).
abstract final class SharedLink {
  static final _patterns = [
    RegExp(r'https?://(?:www\.|m\.)?youtu\.be/([A-Za-z0-9_-]{11})'),
    RegExp(
      r'https?://(?:www\.|m\.|music\.)?youtube\.com/'
      r'(?:watch\?(?:[^\s#]*&)?v=|shorts/|embed/|live/)([A-Za-z0-9_-]{11})',
    ),
  ];

  /// The 11-character video id, or null when [shared] holds no video link.
  static String? youtubeId(String shared) {
    for (final p in _patterns) {
      final m = p.firstMatch(shared);
      if (m != null) return m.group(1);
    }
    return null;
  }

  static String watchUrl(String id) => 'https://www.youtube.com/watch?v=$id';
}
