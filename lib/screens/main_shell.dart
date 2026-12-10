import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';
import '../providers/cart_provider.dart';
import '../theme/app_colors.dart';
import 'home_screen.dart';
import 'products_screen.dart';
import 'coupons_screen.dart';
import 'cart_screen.dart';
import 'profile_screen.dart';
import '../widgets/ad_popup.dart';
import '../widgets/glass.dart';
import '../l10n/app_strings.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});
  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with TickerProviderStateMixin {
  int _selectedIndex = 0;
  String? _pendingCategoryId;
  late List<AnimationController> _bounceCtrl;
  late List<Animation<double>> _bounceAnim;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showAdPopup(context);
    });
    _bounceCtrl = List.generate(
      _items.length,
      (_) => AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 400),
      ),
    );
    _bounceAnim = _bounceCtrl.map((c) {
      return TweenSequence<double>([
        TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.30), weight: 40),
        TweenSequenceItem(tween: Tween(begin: 1.30, end: 0.88), weight: 30),
        TweenSequenceItem(tween: Tween(begin: 0.88, end: 1.0), weight: 30),
      ]).animate(CurvedAnimation(parent: c, curve: Curves.easeOut));
    }).toList();
  }

  @override
  void dispose() {
    for (final c in _bounceCtrl) c.dispose();
    super.dispose();
  }

  void _goToProductsCategory(String categoryId) {
    setState(() {
      _pendingCategoryId = categoryId;
      _selectedIndex = 1;
    });
  }

  List<Widget> get _screens => [
    HomeScreen(onCategoryTap: _goToProductsCategory),
    ProductsScreen(initialCategoryId: _pendingCategoryId),
    const CouponsScreen(),
    const CartScreen(),
    const ProfileScreen(),
  ];

  static const _items = [
    _NavItem(asset: 'assets/icons/nav_home.svg',    label: 'Home'),
    _NavItem(asset: 'assets/icons/nav_product.svg', label: 'Product'),
    _NavItem(asset: 'assets/icons/nav_coupons.svg', label: 'Coupons'),
    _NavItem(asset: 'assets/icons/nav_cart.svg',    label: 'Cart',       showBadge: true),
    _NavItem(asset: 'assets/icons/nav_profile.svg', label: 'My Profile'),
  ];

  void _onTap(int i) {
    setState(() => _selectedIndex = i);
    _bounceCtrl[i].forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final cartCount = context.watch<CartProvider>().totalCount;
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final order = isArabic
        ? List.generate(_items.length, (i) => _items.length - 1 - i)
        : List.generate(_items.length, (i) => i);
    return Scaffold(
      body: IndexedStack(index: _selectedIndex, children: _screens),
      // Floating liquid-glass tab bar.
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
          child: GlassContainer(
            borderRadius: 32,
            blur: 22,
            opacity: 0.72,
            child: SizedBox(
              height: 70,
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Row(
                  children: order.map((i) {
                    final item = _items[i];
                    final isActive = _selectedIndex == i;
                    final color = isActive ? AppColors.primary : AppColors.textMedium;

                    return Expanded(
                      child: GestureDetector(
                        onTap: () => _onTap(i),
                        behavior: HitTestBehavior.opaque,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOut,
                          margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(24),
                            // Selected tab sits in its own pill of lighter glass.
                            color: isActive ? AppColors.primary.withOpacity(0.12) : Colors.transparent,
                            border: Border.all(
                              color: isActive ? Colors.white.withOpacity(0.9) : Colors.transparent,
                              width: 1.2,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              ScaleTransition(
                                scale: _bounceAnim[i],
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    SvgPicture.asset(
                                      item.asset,
                                      width: 30, height: 30,
                                      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
                                    ),
                                    if (item.showBadge && cartCount > 0)
                                      Positioned(
                                        top: 0, right: -4,
                                        child: Container(
                                          width: 18, height: 18,
                                          decoration: const BoxDecoration(
                                            color: AppColors.primary,
                                            shape: BoxShape.circle,
                                          ),
                                          child: Center(
                                            child: Text(
                                              '$cartCount',
                                              style: const TextStyle(
                                                  color: Colors.white, fontSize: 10,
                                                  fontWeight: FontWeight.w700),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                item.label.tr(context),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                                  color: color,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem {
  final String asset;
  final String label;
  final bool showBadge;
  const _NavItem({required this.asset, required this.label, this.showBadge = false});
}
