import 'update_fetcher_stub.dart'
    if (dart.library.io) 'update_fetcher_io.dart'
    if (dart.library.js_interop) 'update_fetcher_web.dart' as impl;

Future<String?> fetchReleaseJson(String url) => impl.fetchReleaseJson(url);
