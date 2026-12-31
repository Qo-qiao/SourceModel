import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app.dart';
import '../core/constants.dart';
import '../core/i18n.dart';
import '../data/update_service.dart';
import '../main.dart';
import 'activity/activity_page.dart';
import 'browse/browse_page.dart';
import 'profile/favorites_page.dart';
import 'profile/settings_page.dart';
import 'profile/update_dialog.dart';
import 'widgets/double_back_exit.dart';

/// 底部 4 Tab：浏览 / 收藏 / 动态 / 设置
/// （收藏与下载记录合并为「收藏」；设置提到一级 Tab，不再有个人中心中间页）
///
/// 底部菜单栏支持两种模式（设置页可切换）：
/// · fixed：始终固定显示；
/// · autoHide：向下滑动内容时隐藏、向上滑动或回到顶部时显示。
class ShellPage extends ConsumerStatefulWidget {
  const ShellPage({super.key});

  @override
  ConsumerState<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends ConsumerState<ShellPage> {
  int _index = 0;
  bool _navHidden = false;
  bool _autoUpdateChecked = false;

  /// 首次侧滑/返回只提示，2 秒内再次返回才退出桌面（防误触）
  static const _exitConfirmWindow = Duration(seconds: 2);

  @override
  void initState() {
    super.initState();
    // 首帧后执行一次自动检查（设置中开启「自动检查并下载更新」时生效）
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoCheckUpdate());
  }

  /// 自动更新：读取 Releases → 比较版本 → 有新版本时展示更新内容并立即下载
  Future<void> _autoCheckUpdate() async {
    if (_autoUpdateChecked) return;
    _autoUpdateChecked = true;
    if (!ref.read(localStoreProvider).autoUpdate) return;
    try {
      final release =
          await fetchLatestRelease(ref.read(servicesProvider).mainDio);
      if (release == null ||
          !isNewerVersion(release.version, AppMeta.version) ||
          !mounted) {
        return;
      }
      await UpdateDialog.show(context, release, autoStart: true);
    } catch (_) {
      // 自动检查失败静默处理，不打扰使用；用户可到设置页手动检查
    }
  }

  // 状态保持：IndexedStack，切换不重建已加载页面
  final _pages = const [
    BrowsePage(),
    FavoritesPage(),
    ActivityPage(),
    SettingsPage(),
  ];

  /// 只处理纵向滚动：向下滑过一定距离后收起菜单栏，向上滑立即恢复
  bool _onScroll(ScrollNotification n) {
    if (ref.read(localStoreProvider).navBarMode != 'autoHide') return false;
    if (n.metrics.axis != Axis.vertical) return false;
    if (n is ScrollUpdateNotification) {
      final delta = n.scrollDelta ?? 0;
      final pixels = n.metrics.pixels;
      if (pixels <= 80) {
        if (_navHidden) setState(() => _navHidden = false);
      } else if (delta > 4 && pixels > 160 && !_navHidden) {
        setState(() => _navHidden = true);
      } else if (delta < -4 && _navHidden) {
        setState(() => _navHidden = false);
      }
    } else if (n is ScrollEndNotification && n.metrics.pixels <= 0) {
      if (_navHidden) setState(() => _navHidden = false);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    I18nScope.watch(context); // 语言切换时重建底部导航
    final th = Theme.of(context);
    final store = ref.watch(localStoreProvider);
    final hide = store.navBarMode == 'autoHide' && _navHidden;
    return DoubleBackExit(
      window: _exitConfirmWindow,
      child: Scaffold(
        body: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: IndexedStack(index: _index, children: _pages),
        ),
        bottomNavigationBar: AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.bottomCenter,
          child: hide
              ? const SizedBox.shrink()
              // 底部栏统一由 theme 的 navigationBarTheme 控制样式，
              // 这里只加一条 1px 上边框，把导航区和内容区分开
              : DecoratedBox(
                  decoration: BoxDecoration(
                    color: th.colorScheme.surface,
                    border: Border(
                      top: BorderSide(color: th.colorScheme.outlineVariant),
                    ),
                  ),
                  child: NavigationBar(
                    selectedIndex: _index,
                    onDestinationSelected: (i) => setState(() {
                      _index = i;
                      _navHidden = false;
                    }),
                    destinations: [
                      NavigationDestination(
                          icon: const Icon(Icons.travel_explore_outlined),
                          selectedIcon: const Icon(Icons.travel_explore),
                          label: tr('浏览', 'Browse')),
                      NavigationDestination(
                          icon: const Icon(Icons.favorite_outline),
                          selectedIcon: const Icon(Icons.favorite),
                          label: tr('收藏', 'Saved')),
                      NavigationDestination(
                          icon: const Icon(Icons.bolt_outlined),
                          selectedIcon: const Icon(Icons.bolt),
                          label: tr('动态', 'Feed')),
                      NavigationDestination(
                          icon: const Icon(Icons.tune_outlined),
                          selectedIcon: const Icon(Icons.tune),
                          label: tr('设置', 'Settings')),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
