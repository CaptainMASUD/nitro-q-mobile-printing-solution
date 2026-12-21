import 'dart:js_interop';

@JS('nitroqInvoke')
external JSPromise<JSString> _nitroqInvoke(JSString action, JSString paramsJson);

@JS('nitroqIsAttached')
external JSBoolean _nitroqIsAttached();

Future<String> invokeNativeBridge(String action, String paramsJson) async {
  final jsResult = await _nitroqInvoke(action.toJS, paramsJson.toJS).toDart;
  return jsResult.toDart;
}

bool isNativeBridgeAttached() {
  try {
    return _nitroqIsAttached().toDart;
  } catch (_) {
    return false;
  }
}
