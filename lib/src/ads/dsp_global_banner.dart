import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ads_config.dart';
import 'test_ad_ids.dart';

/// Banner dùng chung cho cả app, dán sát đáy (mô hình ez_ai): MỘT banner nằm ngoài Navigator nên
/// không bị huỷ/tạo lại khi đổi màn.
///
/// - Chỉ chiếm chỗ khi đã tải xong; chưa có quảng cáo thì không để ô trống.
/// - Ẩn ở các route trong `hiddenRoutes` (splash, onboarding, Premium...).
/// - "No fill" không bỏ cuộc: hỏi lại sau 30s, 1, 2, 4 phút rồi mỗi 5 phút.
/// - Id test/thật và việc ẩn ads do [DspAdsConfig] quyết định.
///
/// Cách dùng:
/// ```dart
/// DspGlobalBanner.configure(adUnitId: '...', hiddenRoutes: {'/splash', '/onboarding'});
/// GetMaterialApp(
///   routingCallback: (r) => DspGlobalBanner.onRoute(r?.current),
///   builder: (context, child) => DspBannerHost(child: child ?? const SizedBox()),
/// );
/// ```
class DspGlobalBanner {
  DspGlobalBanner._();

  static String _adUnitId = '';
  static Set<String> _hiddenRoutes = const {};

  /// Banner đã tải xong và dùng được.
  static final ValueNotifier<bool> isLoaded = ValueNotifier<bool>(false);

  /// Màn hiện tại có cho phép banner không.
  static final ValueNotifier<bool> isRouteAllowed = ValueNotifier<bool>(false);

  static BannerAd? _ad;
  static AdSize _size = AdSize.banner;
  static bool _loading = false;
  static bool _started = false;
  static int _generation = 0;
  static int _retryAttempt = 0;
  static Timer? _retryTimer;
  static Worker? _hideWorker;

  /// Khai báo ad unit và danh sách route KHÔNG hiện banner. Gọi một lần lúc khởi động.
  static void configure({
    required String adUnitId,
    Set<String> hiddenRoutes = const {},
  }) {
    _adUnitId = adUnitId;
    _hiddenRoutes = hiddenRoutes;
  }

  /// Banner có đang hiển thị (đã tải + route cho phép + ads không bị ẩn) không.
  static bool get isShowing =>
      isRouteAllowed.value && isLoaded.value && !DspAdsConfig.isHideAd;

  /// Gắn vào `GetMaterialApp.routingCallback`: truyền `routing?.current`.
  static void onRoute(String? route) {
    final allowed = route != null && !_hiddenRoutes.contains(route);
    // Callback có thể chạy giữa lúc build => cập nhật sau frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      isRouteAllowed.value = allowed;
    });
    if (allowed) _start();
  }

  static void _start() {
    if (_started || _adUnitId.isEmpty) return;
    _started = true;
    // Ads bật/tắt (Pro, Remote Config, consent): tải mới hoặc gỡ banner.
    _hideWorker = ever<bool>(DspAdsConfig.isHideAdRx, (hidden) {
      if (hidden) {
        _clear();
      } else {
        _request();
        _scheduleRetry();
      }
    });
    unawaited(_setupAndRequest());
  }

  static Future<void> _setupAndRequest() async {
    final ctx = Get.context;
    final width = ctx == null ? 360 : MediaQuery.sizeOf(ctx).width.truncate();
    // Cỡ anchored adaptive chuẩn (như ez_ai): banner "large" cao hơn và để lại khoảng trống trên/dưới.
    // ignore: deprecated_member_use
    final size = await AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(
      width,
    );
    if (size != null) _size = size;
    _request();
    _scheduleRetry();
  }

  static void _request() {
    if (DspAdsConfig.isHideAd || _loading || isLoaded.value) return;
    final generation = ++_generation;
    _loading = true;
    final unitId = DspAdsConfig.resolveAdUnitId(
      adUnitId: _adUnitId,
      androidTestId: DspTestAdIds.androidBanner,
      iosTestId: DspTestAdIds.iosBanner,
    );
    _ad = BannerAd(
      adUnitId: unitId,
      size: _size,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (generation != _generation || ad != _ad || DspAdsConfig.isHideAd) {
            ad.dispose();
            return;
          }
          _loading = false;
          isLoaded.value = true;
        },
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          if (generation != _generation) return;
          _ad = null;
          _loading = false;
          isLoaded.value = false;
          debugPrint('DspGlobalBanner: load failed ${error.code} ${error.message}');
        },
      ),
    )..load();
  }

  static void _clear() {
    _generation++;
    _loading = false;
    _ad?.dispose();
    _ad = null;
    isLoaded.value = false;
  }

  static void _scheduleRetry() {
    _retryTimer?.cancel();
    final seconds = isLoaded.value
        ? 60
        : (30 << _retryAttempt.clamp(0, 3)).clamp(30, 300);
    _retryTimer = Timer(Duration(seconds: seconds), () {
      if (isLoaded.value) {
        _retryAttempt = 0;
      } else if (isRouteAllowed.value) {
        _retryAttempt++;
        _request(); // bỏ qua nếu đang có request chạy
      }
      _scheduleRetry();
    });
  }

  /// Widget banner (chỉ dùng khi [isShowing]).
  static Widget render() {
    final ad = _ad;
    if (ad == null) return const SizedBox.shrink();
    return SizedBox(
      width: ad.size.width.toDouble(),
      height: ad.size.height.toDouble(),
      child: AdWidget(ad: ad),
    );
  }

  /// Giải phóng (chủ yếu cho test).
  static void dispose() {
    _retryTimer?.cancel();
    _hideWorker?.dispose();
    _clear();
    _started = false;
  }
}

/// Bọc nội dung app (đặt trong `GetMaterialApp.builder`): banner sát đáy; nội dung phía trên
/// mất phần đệm đáy khi banner hiện. Cây widget luôn cùng một dạng (Column) dù banner có hiện
/// hay không, để Navigator bên trong không bị dựng lại mỗi khi banner tải xong/ẩn đi.
class DspBannerHost extends StatelessWidget {
  const DspBannerHost({super.key, required this.child, this.backgroundColor});

  final Widget child;

  /// Màu nền vùng banner (mặc định `colorScheme.surface`).
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      DspAdsConfig.isHideAdRx.value; // theo dõi cờ ẩn ads
      return ListenableBuilder(
        listenable: Listenable.merge([
          DspGlobalBanner.isLoaded,
          DspGlobalBanner.isRouteAllowed,
        ]),
        builder: (context, _) {
          final mq = MediaQuery.of(context);
          final showing = DspGlobalBanner.isShowing;
          return Column(
            children: [
              Expanded(
                // Banner đã ăn phần đệm đáy (thanh điều hướng/gesture) nên nội dung không đệm nữa.
                child: MediaQuery(
                  data: showing
                      ? mq.copyWith(
                          padding: mq.padding.copyWith(bottom: 0),
                          viewPadding: mq.viewPadding.copyWith(bottom: 0),
                        )
                      : mq,
                  child: child,
                ),
              ),
              if (showing)
                ColoredBox(
                  color: backgroundColor ?? Theme.of(context).colorScheme.surface,
                  child: SizedBox(
                    width: double.infinity,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Center(child: DspGlobalBanner.render()),
                        SizedBox(height: mq.viewPadding.bottom),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      );
    });
  }
}
