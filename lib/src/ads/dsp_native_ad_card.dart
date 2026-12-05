import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ads_config.dart';
import 'test_ad_ids.dart';

/// Native ad dạng thẻ (mẫu dựng sẵn của Google) đặt trong một màn thường, vd. dưới danh sách
/// ngôn ngữ. Khác [DspNativeAdView]: CHỈ chiếm chỗ khi quảng cáo đã tải xong, chưa có/không có
/// thì không để ô trống; ads bị ẩn thì biến mất.
class DspNativeAdCard extends StatefulWidget {
  const DspNativeAdCard({
    super.key,
    required this.adUnitId,
    this.templateType = TemplateType.small,
    this.height = 120,
  });

  final String adUnitId;
  final TemplateType templateType;
  final double height;

  @override
  State<DspNativeAdCard> createState() => _DspNativeAdCardState();
}

class _DspNativeAdCardState extends State<DspNativeAdCard> {
  NativeAd? _ad;
  bool _loaded = false;
  late final Worker _hideWorker;

  @override
  void initState() {
    super.initState();
    _hideWorker = ever<bool>(DspAdsConfig.isHideAdRx, (_) => _onHideChanged());
    _load();
  }

  void _onHideChanged() {
    if (!mounted) return;
    if (DspAdsConfig.isHideAd) {
      _release();
    } else if (_ad == null) {
      _load();
    }
    setState(() {});
  }

  void _load() {
    if (DspAdsConfig.isHideAd) return;
    final unitId = DspAdsConfig.resolveAdUnitId(
      adUnitId: widget.adUnitId,
      androidTestId: DspTestAdIds.androidNative,
      iosTestId: DspTestAdIds.iosNative,
    );
    _ad = NativeAd(
      adUnitId: unitId,
      request: const AdRequest(),
      nativeTemplateStyle: NativeTemplateStyle(templateType: widget.templateType),
      listener: NativeAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          _ad = null;
          debugPrint('DspNativeAdCard: load failed ${error.code} ${error.message}');
        },
      ),
    )..load();
  }

  void _release() {
    _ad?.dispose();
    _ad = null;
    _loaded = false;
  }

  @override
  void dispose() {
    _hideWorker.dispose();
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (DspAdsConfig.isHideAd || !_loaded || ad == null) {
      return const SizedBox.shrink();
    }
    return SizedBox(height: widget.height, child: AdWidget(ad: ad));
  }
}
