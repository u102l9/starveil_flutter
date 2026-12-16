import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../core/share/share_code.dart';
import '../core/share/share_navigator.dart';
import '../shared/ui/kit.dart';
import '../theme.dart';

/// 软件内扫码：识别好友的分享二维码 / 一起看邀请二维码。
/// 二维码内容是介绍页链接（http://…/share.html?c=…）或 qxys:// 深链；
/// 支持相机扫码与「从相册选取图片扫码」（mobile_scanner 的 analyzeImage）。
/// 仅安卓有入口，exe 不支持扫码功能。
class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  final MobileScannerController _controller = MobileScannerController();
  bool _done = false;
  bool _picking = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _handle(String raw) {
    if (_done || !mounted || ShareCode.fromText(raw) == null) return false;
    _done = true;
    ShareNavigator.openText(context, raw);
    Navigator.of(context).pop(raw);
    return true;
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done || !mounted) return;
    for (final Barcode b in capture.barcodes) {
      final String? value = b.rawValue;
      if (value != null && _handle(value)) return;
    }
  }

  /// 从相册选一张图片，用同一个 controller 离线解析二维码。
  Future<void> _pickFromAlbum() async {
    if (_picking || _done) return;
    setState(() => _picking = true);
    String? path;
    try {
      path = await NativeShareBridge.pickImagePath();
    } catch (_) {}
    if (!mounted) return;
    if (path == null || path.isEmpty) {
      setState(() => _picking = false);
      return;
    }
    bool found = false;
    try {
      final BarcodeCapture? cap = await _controller.analyzeImage(path);
      for (final Barcode b in cap?.barcodes ?? const <Barcode>[]) {
        final String? value = b.rawValue;
        if (value != null && _handle(value)) {
          found = true;
          break;
        }
      }
    } catch (_) {}
    if (!mounted) return;
    if (!found) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
          content: Text('这张图片里没识别到旗星影视的分享二维码')));
    }
    setState(() => _picking = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          title: const Text('扫一扫'),
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          actions: <Widget>[
            IconButton(
              icon: const Icon(Icons.photo_library_outlined),
              tooltip: '从相册选取图片扫码',
              onPressed: _picking ? null : _pickFromAlbum,
            ),
          ],
        ),
        body: AmbientBackdrop(child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            MobileScanner(controller: _controller, onDetect: _onDetect),
            // 取景框
            IgnorePointer(
              child: Center(
                child: Container(
                  width: 240,
                  height: 240,
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.transparent),
                    borderRadius: BorderRadius.circular(UiTokens.rXs),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 42,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '对准好友的分享二维码或一起看邀请码\n识别后自动进入对应页面',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: UiTokens.t12,
                        height: 1.7,
                        color: Colors.white.withOpacity(0.82)),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: _picking ? null : _pickFromAlbum,
                    icon: _picking
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.photo_library_outlined, size: 16),
                    label: Text(_picking ? '识别中…' : '从相册选取图片扫码'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white54),
                    ),
                  ),
                ],
              ),
            ),
          ],
        )),
      );
}
