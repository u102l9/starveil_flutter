import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../core/share/share_code.dart';
import '../core/share/share_navigator.dart';
import '../shared/ui/kit.dart';
import '../theme.dart';

/// 软件内扫码：识别好友的分享二维码 / 一起看邀请二维码。
/// 二维码内容是介绍页链接（http://…/share.html?c=…）或 qxys:// 深链，
/// 扫码成功后直接按分享码进入指定页面；仅安卓显示入口。
class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  bool _done = false;

  void _onDetect(BarcodeCapture capture) {
    if (_done || !mounted) return;
    for (final Barcode b in capture.barcodes) {
      final String? value = b.rawValue;
      if (value == null || ShareCode.fromText(value) == null) continue;
      _done = true;
      // 直接按分享码进入指定页面（详情页 / 播放页 / 一起看房间）
      ShareNavigator.openText(context, value);
      Navigator.of(context).pop(value);
      return;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          title: const Text('扫一扫'),
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
        ),
        body: AmbientBackdrop(child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            MobileScanner(onDetect: _onDetect),
            // 取景框
            IgnorePointer(
              child: Center(
                child: Container(
                  width: 240,
                  height: 240,
                  decoration: BoxDecoration(
                    border: Border.all(color: Brand.gold, width: 2),
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 42,
              child: Text(
                '对准好友的分享二维码或一起看邀请码\n识别后自动进入对应页面',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 13,
                    height: 1.7,
                    color: Colors.white.withOpacity(0.82)),
              ),
            ),
          ],
        )),
      );
}
