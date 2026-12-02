import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// Outcome of a Snap payment popup, as reported by the snap.js callbacks.
/// These are UX signals only — enrolment is granted server-side (confirm
/// endpoint / webhook), never from a callback.
enum SnapPayOutcome { success, pending, failed, closed }

/// Pay with Midtrans Snap on web: loads snap.js (once, with the client key),
/// then calls `window.snap.pay(token, callbacks)`. The client key picks the
/// environment: `SB-Mid-…` → sandbox snap.js, anything else → production.
Future<SnapPayOutcome> payWithMidtrans({
  required String snapToken,
  required String clientKey,
}) async {
  await _ensureSnapJs(clientKey);

  final snap = web.window.getProperty('snap'.toJS);
  if (snap == null || !snap.isA<JSObject>()) {
    throw StateError('Midtrans snap.js did not load.');
  }

  final completer = Completer<SnapPayOutcome>();
  void complete(SnapPayOutcome outcome) {
    if (!completer.isCompleted) completer.complete(outcome);
  }

  final options = JSObject();
  options.setProperty(
    'onSuccess'.toJS,
    ((JSObject _) => complete(SnapPayOutcome.success)).toJS,
  );
  options.setProperty(
    'onPending'.toJS,
    ((JSObject _) => complete(SnapPayOutcome.pending)).toJS,
  );
  options.setProperty(
    'onError'.toJS,
    ((JSObject _) => complete(SnapPayOutcome.failed)).toJS,
  );
  options.setProperty(
    'onClose'.toJS,
    (() => complete(SnapPayOutcome.closed)).toJS,
  );

  try {
    (snap as JSObject).callMethod('pay'.toJS, snapToken.toJS, options);
  } catch (_) {
    complete(SnapPayOutcome.failed);
  }
  return completer.future;
}

/// Inject the snap.js `<script>` tag (with `data-client-key`) once; no-op when
/// `window.snap` already exists.
Future<void> _ensureSnapJs(String clientKey) async {
  if (web.window.hasProperty('snap'.toJS).toDart) return;

  // A script tag is already present but snap.js hasn't finished loading.
  if (web.document.querySelector('script[data-client-key]') != null) {
    return _waitForSnap();
  }

  final script = web.document.createElement('script') as web.HTMLScriptElement;
  script.src = clientKey.startsWith('SB-Mid-')
      ? 'https://app.sandbox.midtrans.com/snap/snap.js'
      : 'https://app.midtrans.com/snap/snap.js';
  script.setAttribute('data-client-key', clientKey);

  final loaded = Completer<void>();
  script.addEventListener(
    'load',
    ((web.Event _) {
      if (!loaded.isCompleted) loaded.complete();
    }).toJS,
  );
  script.addEventListener(
    'error',
    ((web.Event _) {
      if (!loaded.isCompleted) {
        loaded.completeError(StateError('Failed to load Midtrans snap.js.'));
      }
    }).toJS,
  );
  web.document.head?.append(script);
  await loaded.future;
}

Future<void> _waitForSnap() async {
  for (var i = 0; i < 100; i++) {
    if (web.window.hasProperty('snap'.toJS).toDart) return;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  throw StateError('Midtrans snap.js did not load.');
}
