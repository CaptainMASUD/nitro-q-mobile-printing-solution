import 'dart:js_interop';

@JS('fetch')
external JSPromise<_JsResponse> _jsFetch(JSString url);

@JS()
@anonymous
extension type _JsResponse(JSObject _) implements JSObject {
  external bool get ok;
  external JSPromise<JSString> text();
}

Future<String?> fetchReleaseJson(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https') return null;

  try {
    final response =
        await _jsFetch(url.toJS).toDart.timeout(const Duration(seconds: 8));
    if (!response.ok) return null;
    final body =
        (await response.text().toDart.timeout(const Duration(seconds: 8))).toDart;
    return body.trim().isEmpty ? null : body;
  } catch (_) {
    return null;
  }
}
