import 'package:flutter/widgets.dart';

import 'store/local_store.dart';

/// 界面语言（仅中文 / English 两套）：
/// - [isEn]：当前是否英文界面，供数据层的格式化 / 标签函数直接读取；
/// - [tr]：内联双语，`tr('中文', 'English')`；
/// - [watchLang]：在页面 build 开头调用一次，登记对语言的依赖，
///   切换语言时该 Widget 会随 [I18nScope] 自动重建。
bool get isEn => LocalStore.I.lang == 'en';

String tr(String zh, String en) => isEn ? en : zh;

/// 语言作用域：把 LocalStore 作为 InheritedNotifier 向下暴露，
/// 所有路由（含弹窗 / 抽屉）都在其下，切换语言时依赖方一起刷新。
class I18nScope extends InheritedNotifier<LocalStore> {
  const I18nScope({super.key, required LocalStore store, required super.child})
      : super(notifier: store);

  /// 登记语言依赖，返回当前是否英文（忽略返回值也可，仅用于订阅刷新）
  static bool watch(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<I18nScope>();
    return (scope?.notifier?.lang ?? LocalStore.I.lang) == 'en';
  }
}
