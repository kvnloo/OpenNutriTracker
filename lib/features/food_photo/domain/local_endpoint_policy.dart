/// Food photos are raw intake and stay on Kevin's own machines. A vision
/// endpoint is accepted only when it is on this device, the LAN, or the
/// tailnet; a public host is refused before any byte is sent.
class LocalEndpointPolicy {
  const LocalEndpointPolicy._();

  static bool isLocal(Uri uri) {
    if (uri.scheme != 'http' && uri.scheme != 'https') return false;
    final host = uri.host.toLowerCase();
    if (host.isEmpty) return false;
    if (host == 'localhost' || host.endsWith('.local')) return true;
    if (host.endsWith('.ts.net')) return true;
    final parts = host.split('.');
    if (parts.length != 4) return host == '::1';
    final o = parts.map(int.tryParse).toList();
    if (o.any((p) => p == null || p < 0 || p > 255)) return false;
    final a = o[0]!, b = o[1]!;
    if (a == 127 || a == 10) return true;
    if (a == 192 && b == 168) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    if (a == 169 && b == 254) return true;
    if (a == 100 && b >= 64 && b <= 127) return true; // tailnet (CGNAT)
    return false;
  }
}
