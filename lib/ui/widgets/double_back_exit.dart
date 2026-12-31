import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/i18n.dart';

/// 根页面二次返回确认：拦截系统返回（含全面屏侧边左右滑动返回），
/// 首次只弹轻提示防止误触退出，[window] 内再次返回才真正退到桌面。
class DoubleBackExit extends StatefulWidget {
  const DoubleBackExit({
    super.key,
    required this.child,
    this.window = const Duration(seconds: 2),
  });

  final Widget child;

  /// 两次返回之间的有效时间窗
  final Duration window;

  @override
  State<DoubleBackExit> createState() => _DoubleBackExitState();
}

class _DoubleBackExitState extends State<DoubleBackExit> {
  Timer? _windowTimer;

  bool get _awaitingSecondBack => _windowTimer?.isActive ?? false;

  void _onBackPressed() {
    if (_awaitingSecondBack) {
      _windowTimer?.cancel();
      _windowTimer = null;
      SystemNavigator.pop();
      return;
    }
    _windowTimer?.cancel();
    _windowTimer = Timer(widget.window, () => _windowTimer = null);
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(
          tr('再滑一次返回桌面', 'Swipe again to return to the home screen'),
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, fontSize: 13),
        ),
        duration: widget.window,
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xE6000000),
        elevation: 0,
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        margin: const EdgeInsets.fromLTRB(40, 0, 40, 12),
      ));
  }

  @override
  void dispose() {
    _windowTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _onBackPressed();
      },
      child: widget.child,
    );
  }
}
