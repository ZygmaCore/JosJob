// =========================================================================
// JosJob — Midtrans Snap payment (facade)
//
// Pays a Snap transaction. The implementation is chosen by a conditional
// import: on web it loads snap.js and calls `window.snap.pay`
// (midtrans_snap_web.dart); every other platform throws UnsupportedError
// (midtrans_snap_stub.dart) — the caller falls back to opening the
// `redirect_url` in a browser tab. Mirrors the open_link conditional-import
// pattern so no extra dependency is needed.
// =========================================================================

export 'midtrans_snap_stub.dart'
    if (dart.library.js_interop) 'midtrans_snap_web.dart';
