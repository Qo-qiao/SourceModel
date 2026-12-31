import 'dart:math';

/// HF 线路健康状态机（PLAN §9：连续 2 次失败切备用，官方连续 5 次成功回切）
class HfFailover {
  bool _onMirror = false;
  int _officialFailStreak = 0;
  int _officialOkStreak = 0;

  bool get onMirror => _onMirror;

  /// 当前请求应使用的 baseURL
  String get baseUrl => _onMirror ? '' : '';

  void recordOfficialFailure() {
    _officialFailStreak++;
    _officialOkStreak = 0;
    if (_officialFailStreak >= 2) {
      _onMirror = true; // 自动切备用：路径与参数不变，仅换 baseURL（§9）
    }
  }

  void recordOfficialSuccess() {
    _officialFailStreak = 0;
    if (_onMirror) {
      _officialOkStreak++;
      if (_officialOkStreak >= 5) {
        _onMirror = false; // 自动回切
      }
    }
  }

  void recordMirrorFailure() {
    // 备用线路也失败：回官方重试一次（用户可见错误由调用方处理）
    _onMirror = false;
    _officialFailStreak = 0;
  }
}

/// 简单指数退避计算
int backoffMs(int attempt) => min(60000, 1000 * pow(2, attempt).toInt());
