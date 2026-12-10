import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ApiService {
  static const String baseUrl = 'https://back.sherykids.com/api/v1';

  // ── Auth token management ─────────────────────────────────────────────────
  static Future<String?> _getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('auth_token');
  }

  static Future<void> saveToken(String token, {String? refresh}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('auth_token', token);
    if (refresh != null) await prefs.setString('refresh_token', refresh);
  }

  static Future<void> clearToken() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auth_token');
    await prefs.remove('refresh_token');
    await prefs.remove('user');
  }

  static Future<bool> isLoggedIn() async {
    final token = await _getToken();
    return token != null && token.isNotEmpty;
  }

  // ── Base request ──────────────────────────────────────────────────────────
  static Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool auth = false,
    bool adminAuth = false,
  }) async {
    final uri = Uri.parse('$baseUrl$path');
    final headers = {'Content-Type': 'application/json', 'Accept': 'application/json'};

    if (auth || adminAuth) {
      final prefs = await SharedPreferences.getInstance();
      final key = adminAuth ? 'admin_token' : 'auth_token';
      final token = prefs.getString(key);
      if (token != null) headers['Authorization'] = 'Bearer $token';
    }

    http.Response response;
    final bodyStr = body != null ? jsonEncode(body) : null;
    const timeout = Duration(seconds: 15);

    switch (method.toUpperCase()) {
      case 'POST':   response = await http.post(uri, headers: headers, body: bodyStr).timeout(timeout); break;
      case 'PUT':    response = await http.put(uri, headers: headers, body: bodyStr).timeout(timeout); break;
      case 'PATCH':  response = await http.patch(uri, headers: headers, body: bodyStr).timeout(timeout); break;
      case 'DELETE': response = await http.delete(uri, headers: headers).timeout(timeout); break;
      default:       response = await http.get(uri, headers: headers).timeout(timeout);
    }

    if (response.statusCode == 401) {
      await _tryRefresh(adminAuth: adminAuth);
      // Retry once with refreshed token
      final prefs = await SharedPreferences.getInstance();
      final newToken = adminAuth
          ? prefs.getString('admin_token')
          : prefs.getString('auth_token');
      if (newToken != null) headers['Authorization'] = 'Bearer $newToken';
      switch (method.toUpperCase()) {
        case 'POST':   response = await http.post(uri, headers: headers, body: bodyStr).timeout(timeout); break;
        case 'PUT':    response = await http.put(uri, headers: headers, body: bodyStr).timeout(timeout); break;
        case 'PATCH':  response = await http.patch(uri, headers: headers, body: bodyStr).timeout(timeout); break;
        case 'DELETE': response = await http.delete(uri, headers: headers).timeout(timeout); break;
        default:       response = await http.get(uri, headers: headers).timeout(timeout);
      }
      // If still 401 after refresh, session is fully expired — return friendly message
      if (response.statusCode == 401) {
        if (!adminAuth) {
          await prefs.remove('auth_token');
          await prefs.remove('refresh_token');
        }
        return {'success': false, 'message': 'Your session has expired. Please log in again.'};
      }
    }

    try {
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      return {'success': false, 'message': 'Unexpected server response (${response.statusCode})'};
    }
  }

  static Future<void> _tryRefresh({bool adminAuth = false}) async {
    final prefs = await SharedPreferences.getInstance();
    final refresh = prefs.getString('refresh_token');
    if (refresh == null) return;
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/auth/refresh'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'refresh': refresh}),
      ).timeout(const Duration(seconds: 10));
      final data = jsonDecode(res.body);
      if (data['success'] == true) {
        final key = adminAuth ? 'admin_token' : 'auth_token';
        await prefs.setString(key, data['token']);
      }
    } catch (_) {}
  }

  // ── Auth ──────────────────────────────────────────────────────────────────
  static Future<Map<String, dynamic>> login(String email, String password) async {
    final res = await _request('POST', '/auth/login', body: {'email': email, 'password': password});
    if (res['success'] == true) {
      await saveToken(res['token'], refresh: res['refresh']);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('user', jsonEncode(res['user']));
    }
    return res;
  }

  static Future<Map<String, dynamic>> register(String name, String email, String phone, String password) async {
    final res = await _request('POST', '/auth/register', body: {'name': name, 'email': email, 'phone': phone, 'password': password});
    if (res['success'] == true) {
      await saveToken(res['token'], refresh: res['refresh']);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('user', jsonEncode(res['user']));
    }
    return res;
  }

  // Sends a 4-digit password-reset code to the given email via Mailgun.
  static Future<Map<String, dynamic>> forgotPassword(String email) async =>
      _request('POST', '/auth/forgot-password', body: {'email': email});

  // Verifies a password-reset code without consuming it.
  static Future<Map<String, dynamic>> verifyResetCode(String email, String code) async =>
      _request('POST', '/auth/verify-reset-code', body: {'email': email, 'code': code});

  // Verifies the code again and sets a new password.
  static Future<Map<String, dynamic>> resetPassword(String email, String code, String password) async =>
      _request('POST', '/auth/reset-password', body: {'email': email, 'code': code, 'password': password});

  static Future<void> logout() async => clearToken();

  static Future<Map<String, dynamic>?> getUser() async {
    final prefs = await SharedPreferences.getInstance();
    final str = prefs.getString('user');
    if (str == null) return null;
    return jsonDecode(str) as Map<String, dynamic>;
  }

  // ── Products ──────────────────────────────────────────────────────────────
  static Future<Map<String, dynamic>> getProducts({int page = 1, int limit = 20, String? search, String? categoryId, String? vendorId, bool? featured, bool? isNewArrival, bool? isWeeklyOffer, String? sortBy}) async {
    var path = '/products?page=$page&limit=$limit&status=active';
    if (search != null) path += '&search=$search';
    if (categoryId != null) path += '&category_id=$categoryId';
    if (vendorId != null) path += '&vendor_id=$vendorId';
    if (featured == true) path += '&featured=true';
    if (isNewArrival == true) path += '&is_new_arrival=true';
    if (isWeeklyOffer == true) path += '&is_weekly_offer=true';
    if (sortBy != null) path += '&sort_by=$sortBy';
    return _request('GET', path);
  }

  static Future<Map<String, dynamic>> getProduct(int id) async => _request('GET', '/products/$id');

  // ── Coupons ───────────────────────────────────────────────────────────────
  static Future<Map<String, dynamic>> getCoupons({int page = 1, int limit = 20, String? vendorId, bool? featured, bool? recentlyAdded}) async {
    var path = '/coupons?page=$page&limit=$limit&status=active';
    if (vendorId != null) path += '&vendor_id=$vendorId';
    if (featured == true) path += '&featured=true';
    if (recentlyAdded == true) path += '&recently_added=true';
    return _request('GET', path);
  }

  static Future<Map<String, dynamic>> getCoupon(int id) async => _request('GET', '/coupons/$id');

  static Future<Map<String, dynamic>> getCouponCategories() async => _request('GET', '/coupon-categories');

  // ── Ads ───────────────────────────────────────────────────────────────────
  static Future<Map<String, dynamic>> getAds() async => _request('GET', '/ads');

  // ── Discount coupon validation ────────────────────────────────────────────
  static Future<Map<String, dynamic>> validateDiscountCode(String code) async =>
      _request('GET', '/discount-coupons/validate/$code');

  // ── Orders ────────────────────────────────────────────────────────────────
  static Future<Map<String, dynamic>> createOrder({
    required List<Map<String, dynamic>> items,
    required String paymentMethod,
    String deliveryMethod = 'address',
    String? discountCode,
    String? address,
  }) async {
    return _request('POST', '/orders', auth: true, body: {
      'items': items,
      'payment_method': paymentMethod,
      'delivery_method': deliveryMethod,
      if (discountCode != null) 'discount_code': discountCode,
      if (address != null) 'address': address,
    });
  }

  static Future<Map<String, dynamic>> createGuestOrder({
    required List<Map<String, dynamic>> items,
    required String paymentMethod,
    String deliveryMethod = 'address',
    String? name,
    String? phone,
    String? email,
    String? address,
    String? discountCode,
  }) async {
    return _request('POST', '/orders/guest', body: {
      'items': items,
      'payment_method': paymentMethod,
      'delivery_method': deliveryMethod,
      if (name != null) 'name': name,
      if (phone != null) 'phone': phone,
      if (email != null && email.isNotEmpty) 'email': email,
      if (address != null) 'address': address,
      if (discountCode != null) 'discount_code': discountCode,
    });
  }

  static Future<Map<String, dynamic>> getMyOrders({int page = 1, String? paymentStatus}) async {
    var path = '/orders/my?page=$page';
    if (paymentStatus != null) path += '&payment_status=$paymentStatus';
    return _request('GET', path, auth: true);
  }

  static Future<Map<String, dynamic>> getOrder(dynamic id, {String type = 'order'}) async =>
      _request('GET', '/orders/$id?type=$type', auth: true);

  // ── QR check — read-only status lookup, does NOT redeem the code ─────────
  static Future<Map<String, dynamic>> scanQR(String qrCode) async =>
      _request('POST', '/qr/check', adminAuth: true, body: {'qr_code': qrCode});

  // ── QR redeem — admin redeems a used code (moves it to "redeemed") ───────
  static Future<Map<String, dynamic>> redeemQR(String qrCode) async =>
      _request('POST', '/qr/redeem', adminAuth: true, body: {'qr_code': qrCode});

  static Future<Map<String, dynamic>> getQRRedemptions() async =>
      _request('GET', '/qr/redemptions', adminAuth: true);

  static Future<Map<String, dynamic>> getQRHistory({String? status}) async {
    var path = '/qr/history?limit=100';
    if (status != null) path += '&status=$status';
    return _request('GET', path, adminAuth: true);
  }

  // ── App settings ──────────────────────────────────────────────────────────

  // Categories
  static Future<Map<String, dynamic>> getCategories() async => _request('GET', '/categories');

  // Banners
  static Future<Map<String, dynamic>> getBanners() async => _request('GET', '/banners');

  // Search
  static Future<Map<String, dynamic>> search(String query, {int limit = 30}) async =>
      _request('GET', '/products?search=${Uri.encodeComponent(query)}&limit=$limit');

  // Search coupons (used for search suggestions/autocomplete)
  static Future<Map<String, dynamic>> searchCoupons(String query, {int limit = 30}) async =>
      _request('GET', '/coupons?search=${Uri.encodeComponent(query)}&limit=$limit&status=active');

  // Get fresh profile (includes saved address)
  static Future<Map<String, dynamic>> getProfile() async => _request('GET', '/auth/me', auth: true);

  // Permanently deactivate the account (status -> 'terminated', blocks future logins)
  static Future<Map<String, dynamic>> terminateAccount() async => _request('DELETE', '/auth/me', auth: true);

  // Update profile
  static Future<Map<String, dynamic>> updateProfile({String? name, String? phone, String? address}) async =>
      _request('PUT', '/auth/me', auth: true, body: {
        if (name != null) 'name': name,
        if (phone != null) 'phone': phone,
        if (address != null) 'address': address,
      });

  // Upload / change profile avatar
  static Future<Map<String, dynamic>> uploadAvatar(File file) async {
    final token = await _getToken();
    final uri = Uri.parse('$baseUrl/auth/me/avatar');
    final request = http.MultipartRequest('POST', uri);
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    request.files.add(await http.MultipartFile.fromPath('avatar', file.path));

    final streamed = await request.send().timeout(const Duration(seconds: 30));
    final response = await http.Response.fromStream(streamed);
    final res = jsonDecode(response.body) as Map<String, dynamic>;

    if (res['success'] == true && res['user'] != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('user', jsonEncode(res['user']));
    }
    return res;
  }

  // Change password
  static Future<Map<String, dynamic>> changePassword(String oldPassword, String newPassword) async =>
      _request('POST', '/auth/change-password', auth: true, body: {
        'old_password': oldPassword,
        'new_password': newPassword,
      });

  static Future<Map<String, dynamic>> getSettings() async => _request('GET', '/settings/public');

  // ── CMS pages ─────────────────────────────────────────────────────────────
  static Future<Map<String, dynamic>> getCmsPage(String slug) async => _request('GET', '/cms/$slug');

  // ── App version / force-update check ─────────────────────────────────────
  static Future<Map<String, dynamic>> getAppVersion() async => _request('GET', '/app/version');

  // ── Push notifications ────────────────────────────────────────────────────
  static Future<Map<String, dynamic>> registerDeviceToken(String token, {String? platform}) async {
    final loggedIn = await isLoggedIn();
    return _request('POST', '/notifications/register-token', auth: loggedIn, body: {
      'token': token,
      if (platform != null) 'platform': platform,
    });
  }

  // ── Payments (Tap) ────────────────────────────────────────────────────────

  // Public payment config: { mode, configured, publishable_key }
  static Future<Map<String, dynamic>> getPaymentConfig() async => _request('GET', '/payments/config');

  // Creates a Tap charge for an existing order and returns a redirect URL to
  // open in a WebView (used for KNET, and for card 3DS if needed).
  static Future<Map<String, dynamic>> createTapCharge({
    required dynamic orderId,
    required String orderType, // 'order' | 'guest_order'
    required String method,    // 'knet' | 'visa'
    String? tokenId,
    bool auth = false,
  }) async => _request('POST', '/payments/tap/charge', auth: auth, body: {
        'order_id': orderId,
        'order_type': orderType,
        'method': method,
        if (tokenId != null) 'token_id': tokenId,
      });

  // Fire-and-forget payment-page diagnostics (where customers drop off / what
  // errors the payment page hits). Never throws and never blocks payment.
  static void logPaymentEvent({
    required dynamic orderId,
    required String orderType,
    required String event,
    String? host,
    String? detail,
  }) {
    try {
      _request('POST', '/payments/client-log', body: {
        'order_id': '$orderId',
        'order_type': orderType,
        'event': event,
        if (host != null) 'host': host,
        if (detail != null) 'detail': detail,
        'platform': Platform.isIOS ? 'ios' : 'android',
      }).catchError((_) => <String, dynamic>{});
    } catch (_) {}
  }

  // Polls the final payment_status for an order after the payment WebView closes.
  static Future<Map<String, dynamic>> getPaymentStatus({
    required dynamic orderId,
    required String orderType,
  }) async => _request('GET', '/payments/tap/status?order_id=$orderId&order_type=$orderType');

  // ── Admin auth ────────────────────────────────────────────────────────────
  static Future<Map<String, dynamic>> adminLogin(String email, String password) async {
    final res = await _request('POST', '/auth/admin/login', body: {'email': email, 'password': password});
    if (res['success'] == true) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('admin_token', res['token']);
      await prefs.setString('refresh_token', res['refresh'] ?? '');
    }
    return res;
  }

  // ── SMS OTP ───────────────────────────────────────────────────────────────
  static Future<Map<String, dynamic>> sendOtp(String phone) async =>
      _request('POST', '/auth/send-otp', body: {'phone': phone});

  static Future<Map<String, dynamic>> verifyOtp(String phone, String code) async =>
      _request('POST', '/auth/verify-otp', body: {'phone': phone, 'code': code});

}
