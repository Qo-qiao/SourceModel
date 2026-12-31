import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/store/local_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 先读完本地设置：启动默认内容源、底部菜单栏模式、竖屏锁定等需要在首帧就生效
  await LocalStore.I.load();
  await applyOrientation(LocalStore.I.portraitLock);
  runApp(const ProviderScope(child: CghApp()));
}

/// 锁定竖屏 / 放开旋转：启动时与设置页切换开关都走这一个口，
/// 免得两处各写一套、下次启动又跟上次的选择对不上。
Future<void> applyOrientation(bool lock) async {
  try {
    await SystemChrome.setPreferredOrientations(
      lock
          ? const [DeviceOrientation.portraitUp]
          /* 不锁时也不放开「倒竖屏」：手机上倒过来用会别扭，横竖各一向就够 */
          : const [
              DeviceOrientation.portraitUp,
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ],
    );
  } catch (_) {
    /* 桌面 / 测试环境没有屏幕方向，忽略即可 */
  }
}

/// LocalStore 全局单例 provider（已在 main 中完成首次加载，load 自身幂等）
final localStoreProvider = ChangeNotifierProvider<LocalStore>((ref) {
  final s = LocalStore.I;
  s.load();
  return s;
});
