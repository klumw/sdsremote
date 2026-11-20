/// Copies raw image data to the operating-system clipboard.
library;

import 'package:flutter/services.dart';

/// Thin bridge to the platform clipboard.
///
/// Flutter's [Clipboard] only supports text, so images are sent as raw RGBA
/// pixels to a native handler registered by the Linux and Windows runners on
/// the `sdsremote/clipboard` channel.
class ClipboardImageService {
  const ClipboardImageService({
    MethodChannel channel = const MethodChannel('sdsremote/clipboard'),
  }) : _channel = channel;

  final MethodChannel _channel;

  /// Copies an image of [width] x [height] pixels to the clipboard.
  ///
  /// [bytes] must contain [width] * [height] * 4 bytes in RGBA order.
  Future<void> setImage({
    required Uint8List bytes,
    required int width,
    required int height,
  }) async {
    await _channel.invokeMethod<void>('setImage', <String, Object>{
      'width': width,
      'height': height,
      'bytes': bytes,
    });
  }
}
