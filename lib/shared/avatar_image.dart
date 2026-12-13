import 'dart:io';

import 'package:flutter/material.dart';
import '../core/cache/avatar_cache.dart';

/// 用户头像：优先展示内部目录里缓存的图片文件，没缓存时走网络并后台落盘。
///
/// 这是全项目唯一会缓存图片文件的地方（其它图片不落盘）。
class AvatarImage extends StatefulWidget {
  const AvatarImage({
    super.key,
    required this.url,
    this.size = 56,
    this.placeholder,
  });
  final String url;
  final double size;
  final Widget? placeholder;

  @override
  State<AvatarImage> createState() => _AvatarImageState();
}

class _AvatarImageState extends State<AvatarImage> {
  File? _file;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AvatarImage old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) {
      _file = null;
      _load();
    }
  }

  Future<void> _load() async {
    final String url = widget.url;
    final File? local = await AvatarCache.instance.local(url);
    if (local != null && mounted) {
      setState(() => _file = local);
      return;
    }
    final File? fetched = await AvatarCache.instance.fetch(url);
    if (fetched != null && mounted && url == widget.url) {
      setState(() => _file = fetched);
    }
  }

  @override
  Widget build(BuildContext context) {
    final File? f = _file;
    if (f != null) {
      return Image.file(
        f,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
      );
    }
    if (widget.url.isEmpty) {
      return widget.placeholder ?? const SizedBox.shrink();
    }
    return Image.network(
      widget.url,
      width: widget.size,
      height: widget.size,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => widget.placeholder ?? const SizedBox.shrink(),
    );
  }
}
