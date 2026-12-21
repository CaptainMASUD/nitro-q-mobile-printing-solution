Future<String> invokeNativeBridge(String action, String paramsJson) async {
  return '{"id":"0","success":false,"error":"Host bridge is only available on Windows WebView2."}';
}

bool isNativeBridgeAttached() => false;
