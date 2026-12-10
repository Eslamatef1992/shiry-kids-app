import 'dart:async';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../theme/app_colors.dart';
import '../l10n/app_strings.dart';
import '../services/api_service.dart';

/// Opens a Tap Payments hosted page (e.g. the KNET bank-authentication
/// redirect) inside a WebView. Once the page navigates back to the backend's
/// `/payments/tap/return` callback, this screen pops itself with `true` — the
/// caller should then poll `ApiService.getPaymentStatus` for the final result.
/// Pops with `false` if the customer cancels.
///
/// Also reports a small non-personal funnel (which host the customer reached,
/// load errors, manual exits) to the backend so abandoned payments can be
/// diagnosed: `pm2 logs | grep PAY-CLIENT`.
class PaymentWebviewScreen extends StatefulWidget {
  final String url;
  // URL prefix that marks the Tap return callback, e.g.
  // 'https://back.sherykids.com/api/v1/payments/tap/return'
  final String returnUrlPrefix;
  // Used only for diagnostics logging.
  final dynamic orderId;
  final String orderType;

  const PaymentWebviewScreen({
    super.key,
    required this.url,
    required this.returnUrlPrefix,
    this.orderId,
    this.orderType = 'order',
  });

  @override
  State<PaymentWebviewScreen> createState() => _PaymentWebviewScreenState();
}

class _PaymentWebviewScreenState extends State<PaymentWebviewScreen> {
  static const _loadTimeout = Duration(seconds: 30);

  late final WebViewController _controller;
  bool _loading = true;
  bool _done = false;
  bool _error = false;
  bool _firstPageFinished = false;
  String _lastHost = '';
  Timer? _timeoutTimer;

  void _log(String event, {String? host, String? detail}) {
    ApiService.logPaymentEvent(
      orderId: widget.orderId ?? '',
      orderType: widget.orderType,
      event: event,
      host: host ?? _lastHost,
      detail: detail,
    );
  }

  String _hostOf(String url) {
    try {
      return Uri.parse(url).host;
    } catch (_) {
      return '';
    }
  }

  void _startTimeout() {
    _timeoutTimer?.cancel();
    _timeoutTimer = Timer(_loadTimeout, () {
      if (!mounted || _done || _firstPageFinished) return;
      _log('load_timeout');
      setState(() {
        _error = true;
        _loading = false;
      });
    });
  }

  @override
  void initState() {
    super.initState();
    _log('open', host: _hostOf(widget.url));
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (req) {
          final uri = Uri.tryParse(req.url);
          final scheme = uri?.scheme.toLowerCase() ?? '';
          // Links such as intent:// or bank-app deep links cannot be opened
          // inside a WebView and would leave a blank "unknown scheme" page.
          // Ignore them (and log) so the payment page stays usable.
          if (scheme.isNotEmpty && scheme != 'http' && scheme != 'https' && scheme != 'about' && scheme != 'data' && scheme != 'blob') {
            _log('blocked_scheme', detail: scheme);
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
        onPageStarted: (url) {
          if (!_done && url.startsWith(widget.returnUrlPrefix)) {
            _done = true;
            _timeoutTimer?.cancel();
            _log('return_reached');
            Navigator.of(context).pop(true);
            return;
          }
          final host = _hostOf(url);
          if (host.isNotEmpty && host != _lastHost) {
            _lastHost = host;
            _log('page_start', host: host);
          }
          if (mounted) setState(() => _loading = true);
        },
        onPageFinished: (_) {
          _firstPageFinished = true;
          _timeoutTimer?.cancel();
          if (mounted) setState(() => _loading = false);
        },
        onWebResourceError: (err) {
          // Only react to failures of the page itself, not images/scripts.
          if (err.isForMainFrame ?? true) {
            _log('load_error', detail: '${err.errorCode} ${err.description}');
            if (mounted && !_done) {
              setState(() {
                _error = true;
                _loading = false;
              });
            }
          }
        },
        onHttpError: (err) {
          final code = err.response?.statusCode;
          if (code != null && code >= 400) {
            _log('http_error', detail: '$code');
          }
        },
      ))
      ..loadRequest(Uri.parse(widget.url));
    _startTimeout();
  }

  @override
  void dispose() {
    _timeoutTimer?.cancel();
    super.dispose();
  }

  void _retry() {
    setState(() {
      _error = false;
      _loading = true;
      _firstPageFinished = false;
    });
    _log('retry');
    _controller.loadRequest(Uri.parse(widget.url));
    _startTimeout();
  }

  // Leaving mid-payment is the most common way a payment gets abandoned, so
  // make sure it is deliberate (the Android back button used to exit at once).
  Future<void> _confirmExit() async {
    if (_done) return;
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Cancel payment?'.tr(context)),
        content: Text('If you leave now your payment will not be completed.'.tr(context)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Continue payment'.tr(context)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('Cancel payment'.tr(context), style: const TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (leave == true && mounted) {
      _log('user_exit');
      _done = true;
      Navigator.of(context).pop(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExit();
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          elevation: 0,
          title: Text('Pay Now'.tr(context), style: const TextStyle(color: Colors.white)),
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: _confirmExit,
          ),
        ),
        body: Stack(children: [
          WebViewWidget(controller: _controller),
          if (_loading && !_error)
            const Center(child: CircularProgressIndicator(color: AppColors.primary)),
          if (_error)
            Container(
              color: Colors.white,
              width: double.infinity,
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.wifi_off_rounded, size: 56, color: AppColors.textLight),
                  const SizedBox(height: 16),
                  Text(
                    "We couldn't load the payment page.".tr(context),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textDark),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Please check your connection and try again. You have not been charged.'.tr(context),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 13, color: AppColors.textMedium),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: _retry,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Text('Try again'.tr(context)),
                    ),
                  ),
                ],
              ),
            ),
        ]),
      ),
    );
  }
}
