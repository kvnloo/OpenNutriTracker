import 'package:flutter/services.dart';

/// Text another app shared to this one (Android's share sheet). The platform
/// side holds the text until Dart asks for it once; asking clears it, so a
/// share is handled exactly once. No plugin and no listener: a pull over a
/// MethodChannel, the same shape as the Health Connect rationale intent.
abstract class ShareReceiver {
  Future<String?> consume();
}

class PlatformShareReceiver implements ShareReceiver {
  static const channel = MethodChannel('com.opennutritracker/share');

  @override
  Future<String?> consume() async {
    try {
      final v = await channel.invokeMethod<String>('consumeSharedText');
      return v == null || v.trim().isEmpty ? null : v;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
