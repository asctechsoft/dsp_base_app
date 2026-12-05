import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ad_frequency_tracker.dart';
import 'ad_load_state.dart';
import 'ads_config.dart';
import 'interstitial_ad_service.dart';

/// Interstitial hiện SAU khi người dùng xong việc, không chặn lúc đang thao tác: khi bấm quay về
/// màn chính từ một màn "hoàn thành" (lưu xong, xuất file xong, xem xong thống kê...).
///
/// Điều kiện hiện: ads bật, app đang foreground, đang ở [homeRoute], ad đã tải, đủ khoảng cách
/// thời gian (qua [DspAdFrequencyTracker] - truyền chung một tracker cho mọi interstitial của app
/// để vừa hiện ở splash thì chưa hiện tiếp ngay) và chưa quá [dailyCap] lần trong ngày.
///
/// ```dart
/// final inter = DspActionInterstitial(
///   adUnitId: '...', homeRoute: '/shell',
///   doneRoutes: {'/gift-edit', '/export'}, frequencyTracker: sharedTracker,
/// );
/// GetMaterialApp(routingCallback: inter.onRoute);
/// ```
class DspActionInterstitial {
  DspActionInterstitial({
    required String adUnitId,
    required this.homeRoute,
    required this.doneRoutes,
    DspAdFrequencyTracker? frequencyTracker,
    this.dailyCap = 5,
    this.showDelay = const Duration(milliseconds: 600),
  }) : service = DspInterstitialAdService(
         adUnitId: adUnitId,
         frequencyTracker: frequencyTracker,
       );

  static const String _prefKey = 'dsp_action_inter_daily';

  final DspInterstitialAdService service;

  /// Màn chính mà quảng cáo được phép hiện trên đó.
  final String homeRoute;

  /// Các màn mà khi bấm quay về [homeRoute] thì coi như đã xong một việc.
  final Set<String> doneRoutes;

  /// Số lần tối đa mỗi ngày.
  final int dailyCap;

  /// Chờ màn chính hiện xong (và toast "đã lưu") rồi mới hiện quảng cáo.
  final Duration showDelay;

  /// Tải trước (gọi sau khi ads khởi động xong và mỗi khi ads được bật lại).
  Future<void> load() => service.load();

  /// Tải nếu chưa từng tải (an toàn khi gọi lặp).
  void ensureLoaded() {
    if (DspAdsConfig.isHideAd) return;
    if (service.state is AdIdle) unawaited(service.load());
  }

  /// Gắn vào `GetMaterialApp.routingCallback`.
  void onRoute(Routing? routing) {
    if (routing == null || routing.isBack != true) return;
    if (routing.current != homeRoute || !doneRoutes.contains(routing.previous)) {
      return;
    }
    Future<void>.delayed(showDelay, maybeShow);
  }

  /// Hiện nếu đủ điều kiện, không đủ thì lặng lẽ bỏ qua. Trả về true nếu đã hiện.
  Future<bool> maybeShow() async {
    if (DspAdsConfig.isHideAd) return false;
    final life = WidgetsBinding.instance.lifecycleState;
    if (life != null && life != AppLifecycleState.resumed) return false;
    if (Get.currentRoute != homeRoute) return false;
    if (await _todayCount() >= dailyCap) return false;
    final state = service.state;
    if (state is! AdLoaded) {
      if (state is AdIdle || state is AdFailed) unawaited(service.load());
      return false; // lần sau sẽ sẵn sàng
    }
    final shown = await service.showIfReady();
    if (shown) await _bump();
    return shown;
  }

  static String get _todayKey {
    final n = DateTime.now();
    return '${n.year}${n.month.toString().padLeft(2, '0')}${n.day.toString().padLeft(2, '0')}';
  }

  Future<int> _todayCount() async {
    final prefs = await SharedPreferences.getInstance();
    final parts = (prefs.getString(_prefKey) ?? '').split(':');
    if (parts.length != 2 || parts[0] != _todayKey) return 0;
    return int.tryParse(parts[1]) ?? 0;
  }

  Future<void> _bump() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, '$_todayKey:${await _todayCount() + 1}');
  }

  void dispose() => service.dispose();
}
