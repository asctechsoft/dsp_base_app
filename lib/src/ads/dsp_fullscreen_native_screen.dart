import 'dart:async';

import 'package:flutter/material.dart';

import 'ads_config.dart';
import 'native_ad_service.dart';

/// Native ad toàn màn hình chen giữa hai bước (vd. onboarding -> Premium): nội dung quảng cáo
/// phủ kín màn, vòng đếm ngược ở góc phải biến thành nút đóng (X) sau [countdownSeconds]; bấm X
/// thì gọi [onContinue]. Nút Back hệ thống không làm gì cho tới khi hết đếm ngược.
///
/// Cần factory native tự đăng ký ở `MainActivity` (layout phủ kín màn hình): truyền id qua
/// [factoryId]. Dùng [DspFullScreenNativeAdScreen.pushOrSkip] thay vì tự điều hướng: nó gọi
/// thẳng [onContinue] khi ads đang ẩn, và màn tự đóng nếu ad không tải được.
class DspFullScreenNativeAdScreen extends StatefulWidget {
  const DspFullScreenNativeAdScreen({
    super.key,
    required this.adUnitId,
    required this.factoryId,
    required this.onContinue,
    this.countdownSeconds = 3,
  });

  final String adUnitId;
  final String factoryId;
  final VoidCallback onContinue;
  final int countdownSeconds;

  static void pushOrSkip(
    BuildContext context, {
    required String adUnitId,
    required String factoryId,
    required VoidCallback onContinue,
    int countdownSeconds = 3,
  }) {
    if (DspAdsConfig.isHideAd) {
      onContinue();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DspFullScreenNativeAdScreen(
          adUnitId: adUnitId,
          factoryId: factoryId,
          onContinue: onContinue,
          countdownSeconds: countdownSeconds,
        ),
      ),
    );
  }

  @override
  State<DspFullScreenNativeAdScreen> createState() =>
      _DspFullScreenNativeAdScreenState();
}

class _DspFullScreenNativeAdScreenState
    extends State<DspFullScreenNativeAdScreen> {
  late final DspNativeAdService _adService;
  bool _adLoaded = false;
  bool _closed = false;
  late int _remaining = widget.countdownSeconds;
  Timer? _countdown;

  @override
  void initState() {
    super.initState();
    _adService = DspNativeAdService(
      adUnitId: widget.adUnitId,
      factoryId: widget.factoryId,
    );
    _load();
    _countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() => _remaining--);
      if (_remaining <= 0) timer.cancel();
    });
  }

  Future<void> _load() async {
    await _adService.load();
    if (!mounted) return;
    if (_adService.isLoaded) {
      setState(() => _adLoaded = true);
    } else {
      _onClose(); // không có quảng cáo thì không giữ người dùng lại
    }
  }

  @override
  void dispose() {
    _countdown?.cancel();
    _adService.dispose();
    super.dispose();
  }

  void _onClose() {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop();
    widget.onContinue();
  }

  @override
  Widget build(BuildContext context) {
    final canClose = _remaining <= 0;
    return PopScope(
      canPop: false, // chỉ nút X (sau đếm ngược) mới đi tiếp
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              _adLoaded
                  ? _adService.render(height: double.infinity)
                  : const Center(
                      child: CircularProgressIndicator(color: Colors.white54),
                    ),
              Positioned(
                top: 12,
                right: 12,
                child: canClose
                    ? _CloseButton(onTap: _onClose)
                    : _CountdownRing(
                        remaining: _remaining,
                        total: widget.countdownSeconds,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CountdownRing extends StatelessWidget {
  const _CountdownRing({required this.remaining, required this.total});

  final int remaining;
  final int total;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 32,
      height: 32,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CircularProgressIndicator(
            value: total == 0 ? 1 : remaining / total,
            strokeWidth: 2,
            backgroundColor: Colors.white24,
            valueColor: const AlwaysStoppedAnimation(Colors.white),
          ),
          Text(
            '$remaining',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: const BoxDecoration(
          color: Colors.black45,
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.close_rounded, size: 20, color: Colors.white),
      ),
    );
  }
}
