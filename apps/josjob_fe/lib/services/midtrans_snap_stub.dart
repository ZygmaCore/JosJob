/// Non-web fallback: Midtrans Snap (snap.js) only runs in a browser. The
/// caller opens the `redirect_url` instead on other platforms.
enum SnapPayOutcome { success, pending, failed, closed }

Future<SnapPayOutcome> payWithMidtrans({
  required String snapToken,
  required String clientKey,
}) {
  throw UnsupportedError('Midtrans Snap is only available on web.');
}
