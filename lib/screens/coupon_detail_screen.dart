import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme/app_colors.dart';
import '../models/product.dart';
import '../providers/cart_provider.dart';
import '../widgets/wavy_app_bar.dart';
import '../widgets/network_image.dart';
import '../l10n/app_strings.dart';
import '../services/api_service.dart';
import '../widgets/glass.dart';
import 'checkout_screen.dart';
import 'guest_checkout_screen.dart';

class CouponDetailScreen extends StatefulWidget {
  final CouponProduct coupon;
  const CouponDetailScreen({super.key, required this.coupon});
  @override
  State<CouponDetailScreen> createState() => _CouponDetailScreenState();
}

class _CouponDetailScreenState extends State<CouponDetailScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabs;
  int _qty = 1;
  // Selected option when the coupon has options (variants); null otherwise.
  CouponVariant? _variant;

  @override
  void initState() {
    super.initState();
    _variant = widget.coupon.defaultVariant;
    _tabs = TabController(length: 2, vsync: this);
    _tabs.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> openGoogleMapsDirections({
    required double latitude,
    required double longitude,
  }) async {
    final Uri url = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=$latitude,$longitude&travelmode=driving',
    );

    if (await canLaunchUrl(url)) {
      await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
      );
    } else {
      throw 'Could not launch Google Maps';
    }
  }

  Future<void> _payNow() async {
    final couponItem = widget.coupon.toCartItem(quantity: _qty, variant: _variant);
    final loggedIn = await ApiService.isLoggedIn();
    if (!mounted) return;

    if (loggedIn) {
      Navigator.push(context, MaterialPageRoute(
        builder: (_) => CheckoutScreen(
          coupons: [couponItem],
          products: const [],
          hasCoupons: true,
        ),
      ));
      return;
    }

    // Not logged in — ask login or guest
    showDialog(
      context: context,
      barrierColor: Colors.black45,
      builder: (_) => _PayDialog(
        onLogin: () {
          Navigator.pop(context);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            Navigator.pushNamed(context, '/login');
          });
        },
        onGuest: () {
          Navigator.pop(context);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            Navigator.push(context, MaterialPageRoute(
              builder: (_) => GuestCheckoutScreen(
                hasProducts: false,
                onSaved: (data) => Navigator.push(context, MaterialPageRoute(
                  builder: (_) => CheckoutScreen(
                    coupons: [couponItem],
                    products: const [],
                    hasCoupons: true,
                    guestName: data['name'],
                    guestEmail: data['email'],
                    guestPhone: data['phone'],
                    initialAddress: data['address'],
                  ),
                )),
              ),
            ));
          });
        },
      ),
    );
  }

  void _addToCart() {
    final cart = context.read<CartProvider>();
    cart.addCoupon(widget.coupon.toCartItem(quantity: _qty, variant: _variant));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Added to cart!'.tr(context)),
        backgroundColor: AppColors.primary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.coupon;
    final v = _variant;
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';

    // When an option is selected its own data wins; anything it leaves empty
    // falls back to the coupon's.
    String pick(String ar, String en, String cAr, String cEn) {
      final own = isArabic && ar.trim().isNotEmpty ? ar : en;
      if (own.trim().isNotEmpty) return own;
      return isArabic && cAr.trim().isNotEmpty ? cAr : cEn;
    }
    final description = v == null
        ? (isArabic && c.descriptionAr.trim().isNotEmpty ? c.descriptionAr : c.description)
        : pick(v.descriptionAr, v.description, c.descriptionAr, c.description);
    final terms = v == null
        ? (isArabic && c.termsAndConditionsAr.trim().isNotEmpty ? c.termsAndConditionsAr : c.termsAndConditions)
        : pick(v.termsAndConditionsAr, v.termsAndConditions, c.termsAndConditionsAr, c.termsAndConditions);
    final price = v?.price ?? c.price;
    final originalPrice = v?.originalPrice ?? c.originalPrice;
    final discountPercent = v?.discountPercent ?? c.discountPercent;
    final expiresAt = v?.expiresAt ?? c.expiresAt;
    final expiryDate = v?.expiryDate ?? c.expiryDate;
    final qrAvailable = v?.qrAvailable ?? c.qrAvailable;
    final outOfStock = v != null ? v.isOutOfStock : c.isOutOfStock;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: WavyAppBar(title: 'Coupons', showBack: true),
      body: Column(children: [
        // ── Breadcrumb ──────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(children: [
            GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Text('Coupons'.tr(context),
                  style: const TextStyle(fontSize: 12, color: AppColors.textMedium,fontWeight: FontWeight.w600)),
            ),
            const Text('  »  ',
                style: TextStyle(fontSize: 12, color: AppColors.textMedium)),
            Text('Coupons Details'.tr(context),
                style: const TextStyle(fontSize: 14, color: AppColors.textDark,
                    fontWeight: FontWeight.w700)),
          ]),
        ),

        // ── Scrollable content ──────────────────────────────────
        Expanded(
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // ── Hero image (uses detail_image when available) ──
              AspectRatio(
                aspectRatio: 16 / 9,
                child: smartImage(
                    c.detailImageUrl.isNotEmpty ? c.detailImageUrl : c.imageUrl,
                    fit: BoxFit.cover,
                    placeholder: Container(
                        color: const Color(0xFFF0F0F0),
                        child: const Icon(Icons.image_outlined,
                            color: Color(0xFFCCCCCC), size: 64))),
              ),

              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  // ── Brand ──
                  Row(children: [
                    ClipOval(
                      child: smartImage(c.brandImageUrl,
                          width: 35, height: 35, fit: BoxFit.cover,
                          placeholder: Container(
                              color: AppColors.primary.withOpacity(0.1),
                              child: const Icon(Icons.storefront_outlined,
                                  size: 16, color: AppColors.primary))),
                    ),
                    const SizedBox(width: 10),
                    Text(c.brandName,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w700,
                            color: AppColors.primary)),
                    const Spacer(),
                    if(c.lat !=null&&c.lng!=null)
                    InkWell(
                      onTap: (){
                        openGoogleMapsDirections(
                            latitude: double.parse(c.lat!),
                            longitude: double.parse(c.lng!));
                      },
                        child: const Icon(Icons.directions,size: 35,)),
                  ]),
                  const SizedBox(height: 14),

                  // ── Options (only for coupons that have them) ──
                  if (c.hasVariants) ...[
                    Text('Choose an option'.tr(context),
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w700,
                            color: AppColors.textDark)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: c.variants.map((opt) {
                        final selected = _variant?.id == opt.id;
                        final label = isArabic && opt.nameAr.trim().isNotEmpty ? opt.nameAr : opt.name;
                        return GestureDetector(
                          onTap: () => setState(() {
                            _variant = opt;
                            _qty = 1;
                          }),
                          child: Opacity(
                            opacity: opt.isOutOfStock ? 0.45 : 1,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: selected ? AppColors.primary : const Color(0xFFF5F5F5),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: selected ? AppColors.primary : const Color(0xFFE5E5E5)),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(label,
                                      style: TextStyle(
                                          fontSize: 14, fontWeight: FontWeight.w700,
                                          color: selected ? Colors.white : AppColors.textDark)),
                                  const SizedBox(height: 2),
                                  Text(opt.isOutOfStock ? 'Out of Stock'.tr(context) : '${opt.price} Kd',
                                      style: TextStyle(
                                          fontSize: 12, fontWeight: FontWeight.w600,
                                          color: selected ? Colors.white : AppColors.textMedium)),
                                ],
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // Price
                  Row(children: [
                    Text('$price Kd',
                        style: const TextStyle(
                            fontSize: 24, fontWeight: FontWeight.w800,
                            color: AppColors.textDark)),
                    const SizedBox(width: 8),
                    Text('$originalPrice Kd',
                        style: const TextStyle(
                            fontSize: 18, color: AppColors.primary,
                            decoration: TextDecoration.lineThrough,
                            decorationColor: AppColors.primary)),
                    const SizedBox(width: 8),
                    Text('-$discountPercent%',
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w700,
                            color: AppColors.primary)),
                  ]),
                  const SizedBox(height: 10),
                  // Countdown
                  _CountdownRow(expiresAt: expiresAt),


                  const SizedBox(height: 32),

                  // ── Quantity picker ────────────────────────────
                  if (!outOfStock)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.08),
                            blurRadius: 20,
                            spreadRadius: 0,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Number Of Cpouons You Want:'.tr(context),
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w700,
                                  color: AppColors.textDark)),
                          const SizedBox(height: 14),
                          Row(children: [
                            _QtyBtn(
                              icon: Icons.remove,
                              onTap: () { if (_qty > 1) setState(() => _qty--); },
                              filled: false,
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Container(
                                height: 48,
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                decoration:  BoxDecoration(
                                    color: const Color(0xffF8F8F8),
                                    borderRadius: BorderRadius.circular(8)
                                ),
                                child: Center(
                                  child: Text('$_qty',
                                      style: const TextStyle(
                                          fontSize: 18, fontWeight: FontWeight.w700,
                                          color: AppColors.textDark)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            _QtyBtn(
                              icon: Icons.add,
                              onTap: () {
                                final max = CartProvider.maxQtyForStock(qrAvailable);
                                if (_qty < max) setState(() => _qty++);
                              },
                              filled: true,
                            ),
                          ]),
                          const SizedBox(height: 16),
                          // ── Pay Now ────────────────────────────────────
                          GlassButton(
                            label: 'Pay Now'.tr(context),
                            height: 44,
                            borderRadius: 12,
                            fontSize: 15,
                            onPressed: outOfStock ? null : _payNow,
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 14),
                  GlassButton(
                    label: outOfStock ? 'Out of Stock'.tr(context) : 'Add To Cart'.tr(context),
                    height: 50,
                    borderRadius: 14,
                    filled: false,
                    onPressed: outOfStock ? null : _addToCart,
                  ),
                  const SizedBox(height: 20),
                  // ── Tabs ──
                  Container(
                    height: 40,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F5F5),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: TabBar(
                      controller: _tabs,
                      indicator: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      indicatorSize: TabBarIndicatorSize.tab,
                      dividerColor: Colors.transparent,
                      labelStyle: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w800),
                      unselectedLabelStyle:
                          const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      labelColor: AppColors.primary,
                      //unselectedLabelColor: AppColors.textMedium,
                      tabs: [
                        Tab(text: 'Description'.tr(context)),
                        Tab(text: 'Terms & Conditions'.tr(context)),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),
                  // ── Tab content ──
                  _tabs.index == 0
                      ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(description,
                              style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  height: 1.3)
                          ),
                        ])
                      : Text(terms,
                          style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              height: 1.3)),

                  const SizedBox(height: 18),

                  // ── Expire / Coupons left ──────────────────────
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8F8F8),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Expire Date'.tr(context),
                            style: const TextStyle(fontSize: 14, color: AppColors.textMedium,
                              fontWeight: FontWeight.w700,)),
                        const SizedBox(height: 4),
                        Text(expiryDate,
                            style: const TextStyle(
                                fontSize: 18, fontWeight: FontWeight.w700,
                                color: AppColors.textDark)),
                      ]),
                      /*Container(width: 1, height: 36, color:Colors.white),
                      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('Coupons Left'.tr(context),
                                style: const TextStyle(fontSize: 11,fontWeight: FontWeight.w600,color: AppColors.textLight)),
                            const SizedBox(height: 4),
                            Text('${c.qrTotal > 0 ? c.qrAvailable : c.couponsLeft}',
                                style: const TextStyle(
                                    fontSize: 14, fontWeight: FontWeight.w700,
                                    color: AppColors.textDark)),
                          ]),*/
                    ]),
                  ),



                  const SizedBox(height: 100),
                ]),
              ),
            ]),
          ),
        ),
      ]),

      // ── Add To Cart ──────────────────────────────────────────────
      /*bottomNavigationBar: Container(
        decoration: BoxDecoration(
            border: Border(top: BorderSide(color: Colors.grey.shade200,width: 1.5)) ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              16, 16, 16, MediaQuery.of(context).padding.bottom + 12),
          child: SizedBox(
            height: 48,
            child: ElevatedButton(
              onPressed: c.isOutOfStock ? null : _addToCart,
              style: ElevatedButton.styleFrom(
                backgroundColor: c.isOutOfStock ? const Color(0xFFCCCCCC) : AppColors.primary,
                disabledBackgroundColor: const Color(0xFFCCCCCC),
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: Text(
                c.isOutOfStock ? 'Out of Stock'.tr(context) : 'Add To Cart'.tr(context),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      ),*/
    );
  }
}

// ── Countdown row ─────────────────────────────────────────────────────────────

class _CountdownRow extends StatefulWidget {
  final DateTime expiresAt;
  const _CountdownRow({required this.expiresAt});
  @override
  State<_CountdownRow> createState() => _CountdownRowState();
}

class _CountdownRowState extends State<_CountdownRow> {
  late Duration _remaining;
  Timer? _timer;

  Duration _calc() {
    final diff = widget.expiresAt.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }

  @override
  void initState() {
    super.initState();
    _remaining = _calc();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _remaining = _calc());
    });
  }

  @override
  void dispose() { _timer?.cancel(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final d = _remaining.inDays;
    final h = _remaining.inHours.remainder(24);
    final s = _remaining.inSeconds.remainder(60);
    return Text(
      '$d ${'Days'.tr(context)} : ${h.toString().padLeft(2, '0')} ${'Hours'.tr(context)} : ${s.toString().padLeft(2, '0')} ${'Sec'.tr(context)}',
      style: const TextStyle(
          fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.primary),
    );
  }
}

// ── Qty button ────────────────────────────────────────────────────────────────

class _QtyBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool filled;
  const _QtyBtn({required this.icon, required this.onTap, required this.filled});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: 36, height: 36,
      decoration: BoxDecoration(
        color: filled ? AppColors.primary : const Color(0xffFFE9E3),
        borderRadius: BorderRadius.circular(8),
       // border: filled ? null : Border.all(color: const Color(0xFFDDDDDD)),
      ),
      child: Icon(icon,
          size: 18,
          color: filled ? Colors.white : AppColors.primary),
    ),
  );
}

// ── Login vs Guest dialog (used by Pay Now) ───────────────────────────────────
class _PayDialog extends StatelessWidget {
  final VoidCallback onLogin;
  final VoidCallback onGuest;
  const _PayDialog({required this.onLogin, required this.onGuest});

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Pay Now',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800,
                    color: AppColors.textDark)),
            const SizedBox(height: 8),
            const Text('How would you like to proceed?',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppColors.textMedium)),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: onLogin,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text('Log In', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: OutlinedButton(
                onPressed: onGuest,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  side: const BorderSide(color: AppColors.primary),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text('Continue as Guest',
                    style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
