// Custom Flutter web bootstrap.
//
// The default loader pulls the CanvasKit renderer from www.gstatic.com. That
// adds a third-party DNS + TLS round trip before the first frame can paint,
// and leaves the app showing a blank page entirely if that host is slow or
// blocked. `flutter build web` already copies CanvasKit into the output, so
// point the loader at that local copy instead: same origin, same CDN as the
// rest of the app, and no external dependency at startup.
{{flutter_build_config}}
{{flutter_js}}

_flutter.loader.load({
  config: {
    canvasKitBaseUrl: "canvaskit/",
  },
});
