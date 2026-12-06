import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:opennutritracker/features/recipe_library/domain/shared_link.dart';

/// What a public video page says about itself. Only the title, channel,
/// description and (when the page offers one) caption text are read.
class VideoInfo {
  final String id;
  final String title;
  final String channel;
  final String description;
  final String captions;

  const VideoInfo({
    required this.id,
    required this.title,
    required this.channel,
    required this.description,
    this.captions = '',
  });
}

class VideoFetchException implements Exception {
  final String message;
  const VideoFetchException(this.message);
  @override
  String toString() => message;
}

/// Reads one public YouTube watch page: no account, no cookies, no key, no
/// yt-dlp. This is the only request the recipe feature makes to the
/// internet, and it is a GET of the very link Kevin shared. The words that
/// come back are then read by the local model only.
class YoutubePageClient {
  static const maxCaptionChars = 12000;
  final http.Client _http;

  YoutubePageClient({http.Client? client}) : _http = client ?? http.Client();

  static const _headers = {
    'user-agent':
        'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) '
        'Chrome/126.0 Mobile Safari/537.36',
    'accept-language': 'en-US,en;q=0.9',
  };

  Future<VideoInfo> fetch(String id) async {
    final http.Response page;
    try {
      page = await _http
          .get(Uri.parse(SharedLink.watchUrl(id)), headers: _headers)
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw const VideoFetchException('Could not reach YouTube.');
    }
    if (page.statusCode != 200) {
      throw VideoFetchException('YouTube answered ${page.statusCode}.');
    }
    final info = parsePage(id, utf8.decode(page.bodyBytes, allowMalformed: true));
    final track = captionTrackUrl(
      utf8.decode(page.bodyBytes, allowMalformed: true),
    );
    if (track == null) return info;
    try {
      final res = await _http
          .get(Uri.parse('$track&fmt=json3'), headers: _headers)
          .timeout(const Duration(seconds: 20));
      if (res.statusCode == 200) {
        return VideoInfo(
          id: info.id,
          title: info.title,
          channel: info.channel,
          description: info.description,
          captions: parseCaptions(utf8.decode(res.bodyBytes)),
        );
      }
    } catch (_) {}
    return info;
  }

  static Map<String, dynamic>? _playerResponse(String html) {
    const marker = 'ytInitialPlayerResponse = ';
    final at = html.indexOf(marker);
    if (at < 0) return null;
    final start = html.indexOf('{', at);
    if (start < 0) return null;
    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var i = start; i < html.length; i++) {
      final c = html[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (c == r'\') {
          escaped = true;
        } else if (c == '"') {
          inString = false;
        }
      } else if (c == '"') {
        inString = true;
      } else if (c == '{') {
        depth++;
      } else if (c == '}') {
        depth--;
        if (depth == 0) {
          try {
            final v = jsonDecode(html.substring(start, i + 1));
            return v is Map<String, dynamic> ? v : null;
          } on FormatException {
            return null;
          }
        }
      }
    }
    return null;
  }

  static VideoInfo parsePage(String id, String html) {
    final details = _playerResponse(html)?['videoDetails'];
    if (details is! Map || details['title'] is! String) {
      throw const VideoFetchException('That page has no video details.');
    }
    return VideoInfo(
      id: id,
      title: details['title'] as String,
      channel: details['author'] is String ? details['author'] as String : '',
      description: details['shortDescription'] is String
          ? details['shortDescription'] as String
          : '',
    );
  }

  /// The first caption track's address, or null when the video has none.
  static String? captionTrackUrl(String html) {
    final tracks = (_playerResponse(html)?['captions']
        as Map?)?['playerCaptionsTracklistRenderer']?['captionTracks'];
    if (tracks is! List || tracks.isEmpty) return null;
    final base = (tracks.first as Map)['baseUrl'];
    if (base is! String) return null;
    final uri = base.startsWith('http')
        ? Uri.parse(base)
        : Uri.parse('https://www.youtube.com$base');
    return uri.host.endsWith('youtube.com') ? uri.toString() : null;
  }

  static String parseCaptions(String json3) {
    try {
      final events = (jsonDecode(json3) as Map)['events'];
      if (events is! List) return '';
      final out = StringBuffer();
      for (final e in events) {
        final segs = e is Map ? e['segs'] : null;
        if (segs is! List) continue;
        for (final s in segs) {
          final t = s is Map ? s['utf8'] : null;
          if (t is String) out.write(t);
        }
        out.write(' ');
        if (out.length > maxCaptionChars) break;
      }
      return out.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    } on FormatException {
      return '';
    }
  }
}
