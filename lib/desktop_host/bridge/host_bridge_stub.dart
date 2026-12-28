import 'dart:async';
import 'dart:typed_data';

Future<String> invokeNativeBridge(String action, String paramsJson) async {
  return '{"id":"0","success":false,"error":"Host bridge is only available on Windows WebView2."}';
}

bool isNativeBridgeAttached() => false;

Stream<bool> get nativeDragActiveStream => const Stream<bool>.empty();

Stream<({String fileName, int sizeBytes, Uint8List bytes})>
    get nativeDroppedFileStream =>
        const Stream<({String fileName, int sizeBytes, Uint8List bytes})>.empty();

Stream<String> get nativeDropErrorStream => const Stream<String>.empty();
