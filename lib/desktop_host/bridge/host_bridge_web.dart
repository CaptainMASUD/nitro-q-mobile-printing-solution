import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

@JS('nitroqInvoke')
external JSPromise<JSString> _nitroqInvoke(JSString action, JSString paramsJson);

@JS('nitroqIsAttached')
external JSBoolean _nitroqIsAttached();

@JS('nitroqOnDragState')
external set _nitroqOnDragState(JSFunction? fn);

@JS('nitroqOnFileDropped')
external set _nitroqOnFileDropped(JSFunction? fn);

@JS('nitroqOnFileDropError')
external set _nitroqOnFileDropError(JSFunction? fn);

final StreamController<bool> _dragActiveController =
    StreamController<bool>.broadcast();
final StreamController<({String fileName, int sizeBytes, Uint8List bytes})>
    _droppedFileController =
    StreamController<({String fileName, int sizeBytes, Uint8List bytes})>.broadcast();
final StreamController<String> _dropErrorController =
    StreamController<String>.broadcast();

bool _dropHandlersRegistered = false;

void _ensureDropHandlersRegistered() {
  if (_dropHandlersRegistered) return;
  _dropHandlersRegistered = true;

  _nitroqOnDragState = ((JSBoolean active) {
    _dragActiveController.add(active.toDart);
  }).toJS;

  _nitroqOnFileDropped = ((JSString rawJson) {
    try {
      final map = jsonDecode(rawJson.toDart) as Map<String, dynamic>;
      final fileName = map['fileName']?.toString() ?? 'Document';
      final b64 = map['base64']?.toString() ?? '';
      if (b64.isEmpty) {
        _dropErrorController.add('Dropped file was empty.');
        return;
      }
      final bytes = base64Decode(b64);
      final sizeBytes = (map['sizeBytes'] as num?)?.toInt() ?? bytes.length;
      _droppedFileController.add((
        fileName: fileName,
        sizeBytes: sizeBytes,
        bytes: bytes,
      ));
    } catch (_) {
      _dropErrorController.add('Could not read the dropped file.');
    }
  }).toJS;

  _nitroqOnFileDropError = ((JSString message) {
    _dropErrorController.add(message.toDart);
  }).toJS;
}

Future<String> invokeNativeBridge(String action, String paramsJson) async {
  _ensureDropHandlersRegistered();
  final jsResult = await _nitroqInvoke(action.toJS, paramsJson.toJS).toDart;
  return jsResult.toDart;
}

bool isNativeBridgeAttached() {
  _ensureDropHandlersRegistered();
  try {
    return _nitroqIsAttached().toDart;
  } catch (_) {
    return false;
  }
}

Stream<bool> get nativeDragActiveStream {
  _ensureDropHandlersRegistered();
  return _dragActiveController.stream;
}

Stream<({String fileName, int sizeBytes, Uint8List bytes})>
    get nativeDroppedFileStream {
  _ensureDropHandlersRegistered();
  return _droppedFileController.stream;
}

Stream<String> get nativeDropErrorStream {
  _ensureDropHandlersRegistered();
  return _dropErrorController.stream;
}
