import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app.dart';
import '../../core/constants.dart';
import '../../core/i18n.dart';
import '../../data/update_service.dart';
import '../../main.dart';
import 'update_dialog.dart';

/// 设置（底部第 4 个 Tab）：外观 / 网络线路 / 数据 / 帮助。
/// 原「个人中心」的二级入口已去掉，设置本身即一级页面。
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  static const String appName = AppMeta.name;

  /// 版本号只在 core/constants.dart 的 [AppMeta] 里维护（有测试对齐 pubspec）
  static const String appVersion = AppMeta.version;

  // ---- 开发者信息 ----
  static const String developerName = '亲卿于情';
  static const String developerHandle = '@Qo-qiao';
  static const String repoLabel = 'https://github.com/Qo-qiao/SourceModel';
  static const String repoUrl = 'https://github.com/Qo-qiao/SourceModel';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    I18nScope.watch(context); // 语言切换后整页文案立即刷新
    final th = Theme.of(context);
    final store = ref.watch(localStoreProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('设置', 'Settings'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _appCard(th),
          const SizedBox(height: 20),
          _sectionTitle(th, tr('通用', 'General')),
          Card(
            child: Column(children: [
              ListTile(
                leading: const Icon(Icons.translate),
                title: Text(tr('语言', 'Language')),
                subtitle: Text(tr('界面语言，切换后立即生效',
                    'Interface language, applied immediately')),),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                          value: 'zh', label: Text(tr('简体中文', '简体中文'))),
                      const ButtonSegment(value: 'en', label: Text('English')),
                    ],
                    selected: {store.lang},
                    onSelectionChanged: (s) => store.setLang(s.first),
                  ),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 20),
          _sectionTitle(th, tr('外观', 'Appearance')),
          Card(
            child: Column(children: [
              ListTile(
                title: Text(tr('主题', 'Theme')),
                subtitle: Text(tr('跟随系统或手动指定浅色 / 深色',
                    'Follow the system, or force light / dark')),
                trailing: const Icon(Icons.contrast, size: 20),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                          value: 'system', label: Text(tr('跟随系统', 'System'))),
                      ButtonSegment(
                          value: 'light', label: Text(tr('浅色', 'Light'))),
                      ButtonSegment(
                          value: 'dark', label: Text(tr('深色', 'Dark'))),
                    ],
                    selected: {store.themeMode},
                    onSelectionChanged: (s) => store.setThemeMode(s.first),
                  ),
                ),
              ),
              const Divider(height: 1),
              SwitchListTile(
                value: store.portraitLock,
                onChanged: (v) {
                  store.setPortraitLock(v);
                  applyOrientation(v);
                },
                title: Text(tr('锁定竖屏', 'Lock portrait')),
                subtitle: Text(tr('默认竖屏；关闭后把手机横过来，界面跟着旋转',
                    'Portrait by default; turn off to rotate the UI with your phone')),
                secondary: const Icon(Icons.screen_lock_portrait_outlined),
              ),
            ]),
          ),
          const SizedBox(height: 20),
          _sectionTitle(th, tr('浏览', 'Browsing')),
          Card(
            child: Column(children: [
              ListTile(
                title: Text(tr('默认内容源', 'Default source')),
                subtitle: Text(tr('启动应用时默认打开的内容源',
                    'Content source opened by default at launch')),
                leading: const Icon(Icons.explore_outlined),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 'modelscope', label: Text('ModelScope')),
                      ButtonSegment(value: 'hf', label: Text('HuggingFace')),
                    ],
                    selected: {store.defaultSource},
                    onSelectionChanged: (s) => store.setDefaultSource(s.first),
                  ),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                title: Text(tr('底部菜单栏', 'Bottom navigation bar')),
                subtitle: Text(tr('固定显示，或向下滑动内容时自动隐藏',
                    'Always visible, or auto-hide when scrolling down')),
                leading: const Icon(Icons.vertical_align_bottom_outlined),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                          value: 'fixed', label: Text(tr('固定显示', 'Fixed'))),
                      ButtonSegment(
                          value: 'autoHide',
                          label: Text(tr('上滑隐藏', 'Auto-hide'))),
                    ],
                    selected: {store.navBarMode},
                    onSelectionChanged: (s) => store.setNavBarMode(s.first),
                  ),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 20),
          _sectionTitle(th, tr('网络', 'Network')),
          Card(
            child: Column(children: [
              SwitchListTile(
                value: store.hfMirror,
                onChanged: store.setHfMirror,
                title: Text(tr('启用 hf-mirror', 'Enable hf-mirror')),
                subtitle: Text(tr(
                    'HuggingFace 请求（模型列表、详情、文件下载）全部走国内镜像站，'
                    '访问更稳定；关闭时官方线路优先，不可达才自动切换',
                    'Route all HuggingFace requests (model list, details, file downloads) '
                    'through the mirror for a more stable connection. When off, the '
                    'official endpoint is preferred and the mirror is used only as fallback')),
                secondary: const Icon(Icons.hub_outlined),
              ),
              const Divider(height: 1),
              ListTile(
                dense: true,
                title: Text(tr('当前 HF 线路', 'Current HF route')),
                trailing: _pill(
                  th,
                  store.hfMirror
                      ? 'hf-mirror'
                      : tr('官方 · 自动容灾', 'Official · auto fallback'),
                  active: store.hfMirror,
                ),
              ),
            ]),
          ),
          const SizedBox(height: 20),
          _sectionTitle(th, tr('数据', 'Data')),
          Card(
            child: ListTile(
              leading: const Icon(Icons.cleaning_services_outlined),
              title: Text(tr('清除浏览缓存', 'Clear browse cache')),
              subtitle: Text(tr('仅清除图片磁盘缓存，不影响收藏、下载记录与设置',
                  'Clears only the image disk cache; saved items, download records and settings are untouched')),
              onTap: () {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(tr('图片缓存将由系统在空间不足时自动清理',
                        'Image cache is cleared by the system automatically when storage is low'))));
              },
            ),
          ),
          const SizedBox(height: 20),
          _sectionTitle(th, tr('帮助', 'Help')),
          Card(
            child: Column(children: [
              ListTile(
                leading: const Icon(Icons.help_outline),
                title: Text(tr('使用说明', 'User guide')),
                trailing: const Icon(Icons.chevron_right, size: 18),
                onTap: () => _help(context),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text(tr('关于', 'About')),
                subtitle: const Text('$appName $appVersion'),
                trailing: const Icon(Icons.chevron_right, size: 18),
                onTap: () => _about(context),
              ),
            ]),
          ),
          const SizedBox(height: 20),
          _sectionTitle(th, tr('更新', 'Updates')),
          Card(
            child: Column(children: [
              SwitchListTile(
                value: store.autoUpdate,
                onChanged: store.setAutoUpdate,
                title: Text(tr('自动检查并下载更新', 'Auto-check and download updates')),
                subtitle: Text(tr(
                    '启动时自动检测新版本；发现后展示更新内容并在应用内下载安装包',
                    'Check for new versions at launch; show release notes and download the APK in-app')),
                secondary: const Icon(Icons.cloud_download_outlined),
              ),
              const Divider(height: 1),
              const _UpdateTile(),
            ]),
          ),
          const SizedBox(height: 20),
          _sectionTitle(th, tr('开发者', 'Developer')),
          _developerCard(th),
        ],
      ),
    );
  }

  /// 开发者：作者署名 + 开源仓库（点击跳浏览器）
  Widget _developerCard(ThemeData th) => Card(
        child: Column(children: [
          ListTile(
            leading: const Icon(Icons.person_outline),
            title: Text('$developerName${tr('（', ' (')}$developerHandle)'),
            subtitle: Text(tr('开发者', 'Developer')),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.code),
            title: const Text('SourceModel'),
            subtitle: const Text(repoLabel),
            trailing: const Icon(Icons.open_in_new, size: 16),
            onTap: () => launchUrl(Uri.parse(repoUrl),
                mode: LaunchMode.externalApplication),
          ),
        ]),
      );

  Widget _appCard(ThemeData th) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    th.colorScheme.primary,
                    th.colorScheme.tertiary,
                  ],
                ),
              ),
              child: const Icon(Icons.layers, color: Colors.white, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(appName,
                      style: th.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(tr('多源模型库 · 直连官方 API · 无需登录',
                      'Multi-source model hub · Direct official APIs · No login required'),
                      style: th.textTheme.bodySmall?.copyWith(
                          color: th.colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
            Text(AppMeta.display,
                style: th.textTheme.bodySmall
                    ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
          ]),
        ),
      );

  Widget _sectionTitle(ThemeData th, String text) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(text,
            style: th.textTheme.labelLarge?.copyWith(
                color: th.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600)),
      );

  Widget _pill(ThemeData th, String text, {bool active = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: active
              ? th.colorScheme.primaryContainer
              : th.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(text,
            style: th.textTheme.bodySmall?.copyWith(
                color: active
                    ? th.colorScheme.onPrimaryContainer
                    : th.colorScheme.onSurfaceVariant)),
      );

  void _help(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(tr('使用说明', 'User guide')),
        content: Text(tr(
            '· 数据全部来自官方网站（ModelScope / HuggingFace），无需登录\n'
            '· 国内网络建议在「设置 → 网络」打开 hf-mirror\n'
            '· 收藏与备注只保存在本机，可在底部「收藏」页按分类整理\n'
            '· 下载记录在「收藏 → 下载记录」中查看与批量删除\n'
            '· 「动态」展示各企业 / 组织最近发布的模型\n'
            '· 关注作者、参与讨论请到原站进行',
            '· All data comes from official sites (ModelScope / HuggingFace); no login required\n'
            '· For networks in mainland China, turn on hf-mirror in Settings → Network\n'
            '· Saved items and notes are stored on this device only; organize them by category in the Saved tab\n'
            '· Download records can be viewed and batch-deleted in Saved → Downloads\n'
            '· The Feed tab shows recent releases from companies / organizations\n'
            '· Follow authors and join discussions on the original sites')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('知道了', 'Got it'))),
        ],
      ),
    );
  }

  void _about(BuildContext context) {
    showAboutDialog(
      context: context,
      applicationName: appName,
      applicationVersion: appVersion,
      applicationIcon: const Icon(Icons.layers, size: 40),
      applicationLegalese: tr(
          '开发者：$developerName（$developerHandle）\n'
          '$repoLabel\n\n'
          '模型数据版权归各发布方与原站所有。\n'
          '本应用仅做浏览、收藏与下载整理，不托管任何资源。',
          'Developer: $developerName ($developerHandle)\n'
          '$repoLabel\n\n'
          'Model data and copyrights belong to their publishers and original sites.\n'
          'This app only provides browsing, saving and download organizing, and hosts no resources.'),
    );
  }
}

/// 版本更新检测：从 GitHub Releases 读取最新版本，与当前版本比较，
/// 有新版本时展示更新说明并可直接下载 APK。
class _UpdateTile extends ConsumerStatefulWidget {
  const _UpdateTile();

  @override
  ConsumerState<_UpdateTile> createState() => _UpdateTileState();
}

class _UpdateTileState extends ConsumerState<_UpdateTile> {
  bool _checking = false;
  String? _status;
  bool _statusError = false;

  @override
  Widget build(BuildContext context) {
    I18nScope.watch(context);
    final errorColor = Theme.of(context).colorScheme.error;
    return ListTile(
      leading: const Icon(Icons.system_update_outlined),
      title: Text(tr('检查更新', 'Check for updates')),
      subtitle: Text(
        _status ?? tr('当前版本 ${AppMeta.display}', 'Current version ${AppMeta.display}'),
        style: _statusError ? TextStyle(color: errorColor) : null,
      ),
      trailing: _checking
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.chevron_right, size: 18),
      onTap: _checking ? null : _check,
    );
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _status = null;
      _statusError = false;
    });
    try {
      final release =
          await fetchLatestRelease(ref.read(servicesProvider).mainDio);
      if (!mounted) return;
      if (release == null) {
        setState(() {
          _status = tr('未找到可用版本', 'No release available');
          _statusError = true;
        });
        return;
      }
      if (!isNewerVersion(release.version, AppMeta.version)) {
        setState(() {
          _status = tr('已是最新版本 ${release.tag}',
              'Up to date (${release.tag})');
          _statusError = false;
        });
        return;
      }
      await UpdateDialog.show(context, release);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _status = tr(
            '检查失败，请检查网络后重试',
            'Check failed. Check your network and retry');
        _statusError = true;
      });
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }
}
