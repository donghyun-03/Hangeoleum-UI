// 이 기기에만 저장하는 설정 (서버가 아니라 휴대폰·브라우저에 저장). 지금은 '자동 로그인' 하나.
// 앱에서는 SharedLocalPrefs(shared_preferences 패키지), 테스트에서는 MemoryLocalPrefs 를 씁니다.
import 'package:shared_preferences/shared_preferences.dart';

abstract class LocalPrefs {
  Future<bool?> getBool(String key);
  Future<void> setBool(String key, bool value);
}

class SharedLocalPrefs implements LocalPrefs {
  // 처음 쓸 때 만듭니다 (테스트처럼 플러그인이 없는 곳에서 앱을 띄워도 죽지 않게)
  late final _prefs = SharedPreferencesAsync();

  @override
  Future<bool?> getBool(String key) => _prefs.getBool(key);

  @override
  Future<void> setBool(String key, bool value) => _prefs.setBool(key, value);
}

class MemoryLocalPrefs implements LocalPrefs {
  final Map<String, bool> _values = {};

  @override
  Future<bool?> getBool(String key) async => _values[key];

  @override
  Future<void> setBool(String key, bool value) async => _values[key] = value;
}
