import 'package:flutter_hbb/common.dart';

/// UU 组件里用的文案。
///
/// 优先走上游语言表；上游没有这个 key 时 `translate()` 会原样返回 key，
/// 这种情况退回中文兜底，避免中文界面里露出英文单词。
String uuT(String key, String fallback) {
  final t = translate(key);
  return t == key ? fallback : t;
}
