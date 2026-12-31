import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants.dart';
import 'core/i18n.dart';
import 'core/theme.dart';
import 'data/api_hf.dart';
import 'data/api_modelscope.dart';
import 'data/feed_api.dart';
import 'data/org_directory.dart';
import 'main.dart';
import 'ui/shell.dart';

/// App 内语言设置（zh / en）→ Flutter Locale，决定所有系统控件文案，
/// 包括文本选择菜单里的复制 / 全选 / 分享，避免跟随系统语言而中英混杂。
Locale appLocale(String lang) => Locale(lang == 'en' ? 'en' : 'zh');

const appSupportedLocales = [Locale('zh'), Locale('en')];

const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = [
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

/// 应用根：主题跟随设置，路由用直连页面跳转
class CghApp extends ConsumerWidget {
  const CghApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(localStoreProvider);
    // I18nScope 包在 MaterialApp 外层：所有路由 / 弹窗 / 抽屉都能随语言切换刷新
    return I18nScope(
      store: store,
      child: MaterialApp(
      title: AppMeta.name,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: switch (store.themeMode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      // 界面语言跟随 App 内设置，而不是系统语言：否则中文界面下
      // 文本选择的「复制 / 全选 / 分享」等系统菜单仍是英文
      locale: appLocale(store.lang),
      supportedLocales: appSupportedLocales,
      localizationsDelegates: appLocalizationsDelegates,
      home: const ShellPage(),
      ),
    );
  }
}

/// 全局服务容器：单例 Dio + 各源 API
final servicesProvider = Provider<AppServices>((ref) {
  return AppServices();
});

class AppServices {
  AppServices() {
    hfDio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 20),
      headers: {'User-Agent': 'SourceModel/1.3'},
    ));
    mainDio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
      headers: {'User-Agent': 'SourceModel/1.3'},
    ));
    hf = HfApi(hfDio);
    ms = ModelScopeApi(mainDio);
    orgs = OrgDirectory(hfDio, () => hf.baseUrl);
    feed = FeedApi(hfDio, mainDio, orgs);
  }

  late final Dio hfDio;
  late final Dio mainDio;
  late final HfApi hf;
  late final ModelScopeApi ms;

  /// 动态：企业 / 组织的新模型发布流（带 10 分钟内存缓存）
  late final FeedApi feed;

  /// HF 发布方归属（组织 vs 个人）识别，带本地缓存
  late final OrgDirectory orgs;

  /// HF 备用线路提示（不点名域名的轻提示）
  String? consumeHfNotice() {
    if (Api.hfMirrorPreferred) return null; // 用户主动选的镜像线路，不用提示
    if (hf.failover.onMirror && !_notifiedMirror) {
      _notifiedMirror = true;
      return tr('HF 官方线路不可达，已启用备用线路',
          'HF official endpoint unreachable, switched to the backup mirror');
    }
    return null;
  }

  bool _notifiedMirror = false;
}
