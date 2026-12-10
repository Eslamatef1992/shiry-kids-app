import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';
import '../theme/app_colors.dart';
import '../models/product.dart';
import '../providers/cart_provider.dart';
import '../services/api_service.dart';
import '../widgets/wavy_app_bar.dart';
import '../widgets/network_image.dart';
import '../widgets/address_method_sheet.dart';
import 'payment_success_screen.dart';
import 'payment_failed_screen.dart';
import 'payment_webview_screen.dart';
import '../l10n/app_strings.dart';

/// `double.toInt()` throws (UnsupportedError) for NaN/Infinity. Coupon/product
/// prices ultimately come from backend strings parsed with `double.tryParse`,
/// which accepts "NaN"/"Infinity" — guard the display conversion so a bad
/// backend value can't crash the build of the coupon/product cards below.
int _safeInt(double v) => v.isFinite ? v.toInt() : 0;

class CheckoutScreen extends StatefulWidget {
  final List<CartCouponItem> coupons;
  final List<CartItem> products;
  final bool hasCoupons;
  // Guest checkout details (only set when the user checked out as a guest)
  final String? guestName;
  final String? guestEmail;
  final String? guestPhone;
  // Address picked before reaching this screen (guest flow), if any
  final String? initialAddress;
  const CheckoutScreen({
    super.key,
    required this.coupons,
    required this.products,
    this.hasCoupons = false,
    this.guestName,
    this.guestEmail,
    this.guestPhone,
    this.initialAddress,
  });
  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  String _delivery = 'address'; // 'address' | 'store'
  String _payment = 'knet';    // 'knet' | 'cod'
  bool _paying = false;
  // True when the bank returned but the server hasn't confirmed the charge yet.
  bool _paymentStillProcessing = false;

  String? _address;
  String? _name;
  String? _phone;
  bool _loadingProfile = false;

  // ── Discount coupon ────────────────────────────────────────────
  final TextEditingController _couponController = TextEditingController();
  String? _discountCode;
  double _discount = 0.0;
  bool _applyingCoupon = false;
  String? _couponMessage;
  bool _couponError = false;

  @override
  void initState() {
    super.initState();
    _address = widget.initialAddress;
    _name = widget.guestName;
    _phone = widget.guestPhone;
    if (_address == null) {
      _loadProfileAddress();
    }
  }

  Future<void> _loadProfileAddress() async {
    final loggedIn = await ApiService.isLoggedIn();
    if (!loggedIn) return;
    setState(() => _loadingProfile = true);
    try {
      final res = await ApiService.getProfile();
      if (!mounted) return;
      if (res['success'] == true) {
        final user = res['user'] as Map<String, dynamic>?;
        if (user != null) {
          setState(() {
            _name = user['name'] as String?;
            _phone = user['phone'] as String?;
            _address = user['address'] as String?;
          });
        }
      }
    } catch (_) {
      // Keep null address; user can still set it manually.
    } finally {
      if (mounted) setState(() => _loadingProfile = false);
    }
  }

  Future<void> _pickLocation() async {
    final result = await pickAddress(context);
    if (result == null || !mounted) return;
    final detail = result['detail'] as String?;
    final manualName = result['name'] as String?;
    final manualPhone = result['phone'] as String?;
    setState(() {
      _address = detail;
      if (manualName != null && manualName.trim().isNotEmpty) _name = manualName;
      if (manualPhone != null && manualPhone.trim().isNotEmpty) _phone = manualPhone;
    });

    final loggedIn = await ApiService.isLoggedIn();
    if (loggedIn && detail != null) {
      await ApiService.updateProfile(
        address: detail,
        name: (manualName != null && manualName.trim().isNotEmpty) ? manualName : null,
        phone: (manualPhone != null && manualPhone.trim().isNotEmpty) ? manualPhone : null,
      );
    }
  }

  double get _subtotal =>
      widget.coupons.fold(0.0, (s, c) => s + c.total) +
      widget.products.fold(0.0, (s, p) => s + p.total);

  int get _totalQty =>
      widget.coupons.fold(0, (s, c) => s + c.quantity) +
      widget.products.fold(0, (s, p) => s + p.quantity);

  @override
  void dispose() {
    _couponController.dispose();
    super.dispose();
  }

  Future<void> _applyCoupon() async {
    final code = _couponController.text.trim();
    if (code.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _applyingCoupon = true;
      _couponMessage = null;
      _couponError = false;
    });
    try {
      final res = await ApiService.validateDiscountCode(code);
      if (!mounted) return;
      if (res['success'] == true) {
        final data = res['data'] as Map<String, dynamic>? ?? {};
        final type = data['type']?.toString();
        final value = double.tryParse('${data['value'] ?? 0}') ?? 0;
        final minOrder = double.tryParse('${data['min_order'] ?? 0}') ?? 0;
        if (_subtotal < minOrder) {
          setState(() {
            _couponError = true;
            _couponMessage = '${'This coupon requires a minimum order of'.tr(context)} ${minOrder.toStringAsFixed(2)} KD';
            _discount = 0;
            _discountCode = null;
          });
        } else {
          final discount = type == 'percentage' ? _subtotal * value / 100 : value;
          setState(() {
            _couponError = false;
            _couponMessage = 'Coupon applied successfully'.tr(context);
            _discount = discount.clamp(0, _subtotal);
            _discountCode = code;
          });
        }
      } else {
        setState(() {
          _couponError = true;
          _couponMessage = res['message']?.toString() ?? 'Invalid coupon code'.tr(context);
          _discount = 0;
          _discountCode = null;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _couponError = true;
        _couponMessage = 'Invalid or expired coupon code'.tr(context);
        _discount = 0;
        _discountCode = null;
      });
    } finally {
      if (mounted) setState(() => _applyingCoupon = false);
    }
  }

  Future<void> _payNow() async {
    // Require a real address when delivering to the customer's address.
    if (widget.products.isNotEmpty && _delivery == 'address' && (_address == null || _address!.trim().isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Please set your delivery address'.tr(context)), backgroundColor: Colors.red),
      );
      await _pickLocation();
      return;
    }

    setState(() => _paying = true);
    try {
      final items = [
        ...widget.coupons.map((c) => {
          'id': c.id,
          'type': 'coupon',
          'qty': c.quantity,
          if (c.variantId != null) 'variant_id': c.variantId,
        }),
        ...widget.products.map((p) => {'id': p.product.id, 'type': 'product', 'qty': p.quantity}),
      ];

      final isLoggedIn = await ApiService.isLoggedIn();
      Map<String, dynamic> res;

      if (isLoggedIn) {
        res = await ApiService.createOrder(
          items: items,
          paymentMethod: _payment,
          deliveryMethod: _delivery,
          discountCode: _discountCode,
          address: _address,
        );
      } else {
        res = await ApiService.createGuestOrder(
          items: items,
          paymentMethod: _payment,
          deliveryMethod: _delivery,
          name: widget.guestName,
          phone: widget.guestPhone,
          email: widget.guestEmail,
          address: _address,
          discountCode: _discountCode,
        );
      }

      if (!mounted) return;

      if (res['success'] == true) {
        final order = res['data'] as Map<String, dynamic>? ?? {};
        final orderId = order['order_number'] as String? ??
            '#${DateTime.now().millisecondsSinceEpoch % 100000}';
        final discount = double.tryParse('${order['discount'] ?? 0}') ?? 0.0;
        final shipping = double.tryParse('${order['shipping_fees'] ?? 0}') ?? 0.0;
        final delivery = double.tryParse('${order['delivery_fees'] ?? 0}') ?? 0.0;

        // For KNET, send the user into Tap's KNET (bank-authentication)
        // redirect flow before treating the order as paid.
        if (_payment == 'knet') {
          final dbId = order['id'];
          final orderType = isLoggedIn ? 'order' : 'guest_order';
          final paid = await _payWithTapKnet(orderId: dbId, orderType: orderType);
          if (!mounted) return;
          if (!paid) {
            Navigator.push(context, MaterialPageRoute(
              builder: (_) => PaymentFailedScreen(
                message: _paymentStillProcessing
                    ? 'We are still confirming your payment with the bank. '
                      'Please do NOT pay again — check My Coupons in a few minutes. '
                      'If the payment did not go through, any amount held by your bank is released automatically.'
                    : null,
              ),
            ));
            return;
          }
        }

        // For Knet/Visa, QR codes are assigned after Tap confirms payment,
        // so we re-fetch the order to get the now-assigned QR codes.
        if (_payment == 'knet' || _payment == 'visa') {
          try {
            final dbId = order['id'];
            final orderType = isLoggedIn ? 'order' : 'guest_order';
            final refreshed = await ApiService.getOrder(dbId, type: orderType);
            if (refreshed['success'] == true) {
              order.addAll(refreshed['data'] as Map<String, dynamic>? ?? {});
            }
          } catch (_) {}
        }

        // Real per-unit QR codes uploaded by the admin for any purchased
        // coupons (assigned in upload order). Fall back to the generated
        // order QR if none were assigned.
        /*final couponQrCodes = (order['coupon_qr_codes'] as List?) ?? [];
        final couponQrImages = couponQrCodes
            .map((c) => (c as Map)['image']?.toString())
            .whereType<String>()
            .where((s) => s.isNotEmpty)
            .map((s) => s.startsWith('http') ? s : 'https://back.sherykids.com$s')
            .toList();*/
        final qrUrls = (order['coupon_qr_codes'] as List? ?? [])
            .map((q) => q['image'].toString())
            .where((img) => img.isNotEmpty)
            .toList();

        context.read<CartProvider>().clear();

        Navigator.pushReplacement(context, MaterialPageRoute(
          builder: (_) => PaymentSuccessScreen(
            orderId: orderId,
            subtotal: _subtotal,
            discount: discount,
            shippingFees: shipping,
            deliveryFees: delivery,
            couponQrImages: qrUrls,
          ),
        ));
      } else {
        Navigator.push(context, MaterialPageRoute(
          builder: (_) => PaymentFailedScreen(message: res['message'] as String?),
        ));
      }
    } catch (e) {
      if (!mounted) return;
      Navigator.push(context, MaterialPageRoute(
        builder: (_) => PaymentFailedScreen(message: e.toString()),
      ));
    } finally {
      if (mounted) setState(() => _paying = false);
    }
  }

  // Creates a Tap charge for the KNET source and opens Tap's hosted
  // bank-authentication page in a WebView. Returns true only once the
  // order's payment_status is confirmed as 'paid'.
  Future<bool> _payWithTapKnet({required dynamic orderId, required String orderType}) async {
    _paymentStillProcessing = false;
    try {
      final chargeRes = await ApiService.createTapCharge(
        orderId: orderId,
        orderType: orderType,
        method: 'knet',
        auth: orderType == 'order',
      );
      if (chargeRes['success'] != true) return false;

      final data = chargeRes['data'] as Map<String, dynamic>? ?? {};
      final redirectUrl = data['redirect_url'] as String?;
      if (redirectUrl == null || redirectUrl.isEmpty) {
        // Already settled without a redirect (unlikely for KNET).
        return (data['status']?.toString().toUpperCase() == 'CAPTURED');
      }

      if (!mounted) return false;
      final returned = await Navigator.push<bool>(context, MaterialPageRoute(
        builder: (_) => PaymentWebviewScreen(
          url: redirectUrl,
          returnUrlPrefix: '${ApiService.baseUrl}/payments/tap/return',
          orderId: orderId,
          orderType: orderType,
        ),
      ));

      if (!mounted) return false;

      // The payment page closes as soon as the bank redirects back, which is
      // often BEFORE the server has confirmed the charge with Tap. Keep
      // checking while the status is still "pending" so a successful payment
      // is never reported as failed (that caused customers to pay twice).
      // If the user closed the page manually, check once only.
      final maxChecks = returned == true ? 15 : 1;
      for (var i = 0; i < maxChecks; i++) {
        final statusRes = await ApiService.getPaymentStatus(orderId: orderId, orderType: orderType);
        final s = statusRes['data']?['payment_status'];
        if (s == 'paid') return true;
        if (s == 'failed' || s == 'refunded') return false;
        if (i < maxChecks - 1) {
          await Future.delayed(const Duration(seconds: 2));
          if (!mounted) return false;
        }
      }
      if (returned == true) {
        _paymentStillProcessing = true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  // ── Coupon discount input ───────────────────────────────────────
  Widget _buildCouponField() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: const Color(0xFFF5F5F5),
                borderRadius: BorderRadius.circular(10),
              ),
              child: TextField(
                controller: _couponController,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _applyCoupon(),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  isCollapsed: true,
                  hintText: 'Enter Coupon Discount'.tr(context),
                  hintStyle: const TextStyle(fontSize: 14, color: AppColors.textMedium),
                ),
                style: const TextStyle(fontSize: 13, color: AppColors.textDark),
              ),
            ),
          ),
          const SizedBox(width: 10),
          // NOTE: Don't use ElevatedButton here. On the iOS Simulator,
          // an ElevatedButton (Material/InkWell + elevation machinery)
          // placed in the same Row as an active TextField can hang the
          // raster thread while compositing, which freezes the whole
          // Checkout screen whenever a coupon is in the cart (the only
          // time this coupon field is shown). A plain GestureDetector +
          // Container gives the same look without the Material overlay
          // that triggers the hang — same pattern as the SvgPicture
          // colorFilter workaround in _RadioOption below.
          GestureDetector(
            onTap: _applyingCoupon ? null : _applyCoupon,
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 22),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(10),
              ),
              child: _applyingCoupon
                  ? const SizedBox(width: 16, height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text('Submit'.tr(context), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white)),
            ),
          ),
        ]),
        if (_couponMessage != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_couponMessage!,
                style: TextStyle(fontSize: 11,
                    color: _couponError ? Colors.red : const Color(0xFF1DB76A))),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: WavyAppBar(title: 'Checkout'.tr(context), showBack: true),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 100),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

          // ── Shipping Details (only when the cart has physical products) ──
          if (widget.products.isNotEmpty) ...[
            _SectionLabel('Shipping Details'),
            const SizedBox(height: 8),
            _ShippingCard(
              name: _name,
              phone: _phone,
              address: _address,
              loading: _loadingProfile,
              onTap: _pickLocation,
            ),
            const SizedBox(height: 18),
          ],

          // ── Cart Items ────────────────────────────────────────
          _SectionLabel('${'Cart Item'.tr(context)}($_totalQty)'),
          const SizedBox(height: 8),

          if (widget.coupons.isNotEmpty) ...[
            _SubLabel('Coupons'),
            ...widget.coupons.map((c) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _CheckoutCouponCard(item: c),
            )),
          ],

          if (widget.products.isNotEmpty) ...[
            if (widget.coupons.isNotEmpty) _SubLabel('Products'),
            ...widget.products.map((p) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _CheckoutProductCard(item: p),
            )),
          ],

          const SizedBox(height: 8),

          // ── Summary ───────────────────────────────────────────
          _SectionLabel('Summary', primary: true),
          const SizedBox(height: 8),
          _CheckoutSummary(
            subtotal: _subtotal,
            discount: _discount,
            couponField: _buildCouponField(),
            hasProducts: widget.products.isNotEmpty,
          ),
          const SizedBox(height: 18),

          // ── Delivery Method (only when the cart has physical products) ──
          if (widget.products.isNotEmpty) ...[
            _SectionLabel('Delivery Method', primary: true),
            const SizedBox(height: 8),
            _OptionCard(children: [
              _RadioOption(
                icon: Icons.local_shipping_outlined,
                label: 'Delivery To My Address',
                selected: _delivery == 'address',
                onTap: () => setState(() => _delivery = 'address'),
              ),
              const Divider(height: 1, indent: 16, endIndent: 16, color: Color(0xFFF0F0F0)),
              _RadioOption(
                icon: Icons.store_outlined,
                label: 'Pickup From Store',
                selected: _delivery == 'store',
                onTap: () => setState(() => _delivery = 'store'),
              ),
            ]),
            const SizedBox(height: 18),
          ],

          // ── Payment Method ────────────────────────────────────
          _SectionLabel('Payment Method', primary: true),
          const SizedBox(height: 8),
          _OptionCard(children: [
            _RadioOption(
              svgAsset: 'assets/icons/knet_logo.png',
              label: 'Knet',
              selected: _payment == 'knet',
              onTap: () => setState(() => _payment = 'knet'),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16, color: Color(0xFFF0F0F0)),
            _RadioOption(
              svgAsset: 'assets/icons/visa_card.svg',
              label: 'Cash On Delivery',
              selected: _payment == 'cod',
              disabled: widget.hasCoupons,
              onTap: widget.hasCoupons ? null : () => setState(() => _payment = 'cod'),
            ),
          ]),

          // QR notice when coupons present
          if (widget.hasCoupons) ...[
            const SizedBox(height: 12),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.campaign_outlined, color: AppColors.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'The QR Code Will Be Displayed Immediately After The Payment Is Completed.'.tr(context),
                  style: const TextStyle(fontSize: 12, color: AppColors.textMedium, height: 1.4),
                ),
              ),
            ]),
          ],
        ]),
      ),

      // ── Pay Now ───────────────────────────────────────────────
      bottomNavigationBar: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        child: SizedBox(
          height: 52,
          child: ElevatedButton(
            onPressed: _paying ? null : _payNow,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: _paying
                ? const SizedBox(width: 22, height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                : Text('Pay Now'.tr(context),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ),
        ),
      ),
    );
  }
}

// ─── Widgets ──────────────────────────────────────────────────────────────────

class _SectionLabel extends StatelessWidget {
  final String text;
  final bool primary;
  const _SectionLabel(this.text, {this.primary = false});
  @override
  Widget build(BuildContext context) => Text(text.tr(context),
      style: TextStyle(
        fontSize: 14, fontWeight: FontWeight.w700,
        color: primary ? AppColors.primary : AppColors.textMedium,
      ));
}

class _SubLabel extends StatelessWidget {
  final String text;
  const _SubLabel(this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(text.tr(context),
        style: const TextStyle(fontSize: 14, color: Colors.black, fontWeight: FontWeight.w600)),
  );
}

class _ShippingCard extends StatelessWidget {
  final String? name;
  final String? phone;
  final String? address;
  final bool loading;
  final VoidCallback onTap;
  const _ShippingCard({this.name, this.phone, this.address, this.loading = false, required this.onTap});

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 4, offset: Offset(0, 2))],
        ),
        child: const Center(
          child: SizedBox(width: 18, height: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary)),
        ),
      );
    }

    if (address == null || address!.trim().isEmpty) {
      return GestureDetector(
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: const Color(0xFFFFEDED),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Stack(children: [
              const Icon(Icons.location_on, color: AppColors.primary, size: 22),
              Positioned(
                right: 0, bottom: 0,
                child: Container(
                  width: 10, height: 10,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: AppColors.primary),
                  child: const Icon(Icons.add, size: 8, color: Colors.white),
                ),
              ),
            ]),
            const SizedBox(width: 8),
            Text('Set Your Location'.tr(context),
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.primary)),
          ]),
        ),
      );
    }

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 4, offset: Offset(0, 2))],
        ),
        child: Row(children: [
          Container(
            width: 40, height: 40,
            decoration: BoxDecoration(
              color: AppColors.primary.withOpacity(0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.location_on, color: AppColors.primary, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (name != null && name!.isNotEmpty)
                Text(name!, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textDark)),
              Text(address!,
                  maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, color: AppColors.textMedium,fontWeight: FontWeight.w600)),
              if (phone != null && phone!.isNotEmpty)
                Text(phone!, style: const TextStyle(fontSize: 12, color: Colors.black,fontWeight: FontWeight.w600)),
            ]),
          ),
          const Icon(Icons.chevron_right, color: AppColors.textMedium, size: 20),
        ]),
      ),
    );
  }
}

class _CheckoutCouponCard extends StatelessWidget {
  final CartCouponItem item;
  const _CheckoutCouponCard({required this.item});

  @override
  Widget build(BuildContext context) {
    return Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 4)],
    ),
    child: Row(children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: smartImage(item.imageUrl, width: 60, height: 60, fit: BoxFit.cover),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(item.variantName != null ? '${item.title} - ${item.variantName}' : item.title,
              maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textDark)),
          Row(children: [
            ClipOval(
              child: smartImage(item.brandImageUrl, width: 14, height: 14, fit: BoxFit.cover,
                  placeholder: Container(
                      color: AppColors.primary.withOpacity(0.1),
                      child: const Icon(Icons.storefront_outlined,
                          size: 10, color: AppColors.primary))),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(item.brandName,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppColors.primary, fontWeight: FontWeight.w600)),
            ),
          ]),
          Row(children: [
            Flexible(
              child: Text('${item.price} Kd',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textDark)),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text('${item.originalPrice} Kd',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppColors.textLight,
                      decoration: TextDecoration.lineThrough)),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(item.discount,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppColors.primary, fontWeight: FontWeight.w600)),
            ),
          ]),
          Text('${'Qty:'.tr(context)} ${item.quantity}',
              style: const TextStyle(fontSize: 11, color: AppColors.textMedium)),
        ]),
      ),
    ]),
  );
  }
}

class _CheckoutProductCard extends StatelessWidget {
  final CartItem item;
  const _CheckoutProductCard({required this.item});

  @override
  Widget build(BuildContext context) {
    final p = item.product;
    final catLabel = (p.category == 'birthday' ? 'Birthday' : "Mother's Day").tr(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 4)],
      ),
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: smartImage(p.imageUrl, width: 60, height: 60, fit: BoxFit.cover),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.name,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textDark)),
            Text(catLabel,
                style: const TextStyle(fontSize: 11, color: AppColors.primary, fontWeight: FontWeight.w600)),
            Text('${p.price} Kwd',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textDark)),
            Text('${'Qty:'.tr(context)} ${item.quantity}',
                style: const TextStyle(fontSize: 11, color: AppColors.textMedium)),
          ]),
        ),
      ]),
    );
  }
}

class _CheckoutSummary extends StatelessWidget {
  final double subtotal;
  final double discount;
  final Widget? couponField;
  final bool hasProducts;
  const _CheckoutSummary({required this.subtotal, this.discount = 0, this.couponField, this.hasProducts = true});

  // Flat delivery fee charged by the backend when the order contains at
  // least one product (see order.controller.js: delivery_fees). Coupon-only
  // orders aren't shipped, so no delivery fee applies for them.
  static const double deliveryFee = 1.5;

  @override
  Widget build(BuildContext context) {
    final total = (subtotal - discount + (hasProducts ? deliveryFee : 0)).clamp(0, double.infinity);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 4)],
      ),
      child: Column(children: [
        if (couponField != null) couponField!,
        _Row('Subtotal', '${subtotal.toStringAsFixed(2)} Kw'),
        _Row('Discount', '-${discount.toStringAsFixed(2)} Kw', valueColor: AppColors.primary),
        _Row('Shipping Fees', '0.00 Kw'),
        if (hasProducts) _Row('Delivery Fees', '${deliveryFee.toStringAsFixed(2)} Kw'),
        const Divider(height: 16, color: Color(0xFFF0F0F0)),
        _Row('Total', '${total.toStringAsFixed(2)} Kwd', valueBold: true, valueColor: AppColors.primary),
      ]),
    );
  }
}

class _Row extends StatelessWidget {
  final String label, value;
  final Color? valueColor;
  final bool valueBold;
  const _Row(this.label, this.value, {this.valueColor, this.valueBold = false});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      Text(label.tr(context), style: const TextStyle(fontSize: 14, color: AppColors.textMedium,fontWeight: FontWeight.w600)),
      Text(value, style: TextStyle(
        fontSize: 13,
        color: valueColor ?? AppColors.textDark,
        fontWeight: valueBold ? FontWeight.w800 : FontWeight.w600,
      )),
    ]),
  );
}

class _OptionCard extends StatelessWidget {
  final List<Widget> children;
  const _OptionCard({required this.children});
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 4)],
    ),
    child: Column(children: children),
  );
}

class _RadioOption extends StatelessWidget {
  final IconData? icon;
  final String? svgAsset;
  final String label;
  final bool selected;
  final bool disabled;
  final VoidCallback? onTap;
  const _RadioOption({
    this.icon, this.svgAsset, required this.label,
    required this.selected, this.disabled = false, this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final textColor = disabled ? AppColors.textLight : AppColors.textDark;
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(children: [
          // Icon
          Container(
            width: 46, height: 36,
            decoration: BoxDecoration(
              color: disabled ? const Color(0xFFF5F5F5) : const Color(0xFFF8F8F8),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFEEEEEE)),
            ),
            child: svgAsset != null
                ? Padding(
                    padding: const EdgeInsets.all(6),
                    child: svgAsset!.endsWith('.svg')
                        // NOTE: Don't pass `colorFilter` to SvgPicture here.
                        // On the iOS Simulator, SvgPicture + a non-null
                        // colorFilter can hang the raster thread while
                        // compositing this asset, which froze the whole
                        // Checkout screen whenever a coupon was in the cart
                        // (that's the only time `disabled` becomes true for
                        // this option). Opacity gives the same "greyed out"
                        // look without touching the SVG's color filter.
                        ? Opacity(
                            opacity: disabled ? 0.4 : 1.0,
                            child: SvgPicture.asset(svgAsset!, fit: BoxFit.contain),
                          )
                        : Image.asset(svgAsset!, fit: BoxFit.contain,
                            color: disabled ? AppColors.textLight : null),
                  )
                : icon != null
                    ? Icon(icon, color: disabled ? AppColors.textLight : AppColors.primary, size: 20)
                    : null,
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(label.tr(context),
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: textColor))),
          // Radio
          Container(
            width: 20, height: 20,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? AppColors.primary : (disabled ? AppColors.textLight : const Color(0xFFCCCCCC)),
                width: 2,
              ),
            ),
            child: selected
                ? Center(
                    child: Container(
                      width: 10, height: 10,
                      decoration: const BoxDecoration(shape: BoxShape.circle, color: AppColors.primary),
                    ),
                  )
                : null,
          ),
        ]),
      ),
    );
  }
}
