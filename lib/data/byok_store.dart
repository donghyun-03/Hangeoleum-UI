// 사용자 AI 키(BYOK) 저장 — 이 기기(휴대폰·브라우저)에만 저장하고 한걸음 서버(Firebase)에는 올리지 않아요.
// 계정마다 따로 저장해요 (키 이름 'byok.<사용자 id>'). 다른 계정으로 로그인하면 그 계정의 키를 써요.
//
// 지금은 자동 로그인 설정과 같은 저장소(shared_preferences)를 써요. 웹이면 브라우저 저장소라서
// 그 브라우저를 쓰는 사람은 볼 수 있어요 → 화면에서 "공용 PC 에서는 다 쓰고 지우기"를 안내해요.
// 더 안전하게 하려면 flutter_secure_storage 같은 보안 저장소로 이 클래스만 바꾸면 돼요.
import 'dart:convert';

import '../services/llm_config.dart';
import 'local_prefs.dart';

class ByokStore {
  ByokStore(this._prefs);
  final LocalPrefs _prefs;

  static String keyOf(String userId) => 'byok.$userId';

  Future<LlmConfig?> load(String userId) async {
    final raw = await _prefs.getString(keyOf(userId));
    if (raw == null || raw.isEmpty) return null;
    try {
      return LlmConfig.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {
      return null; // 깨진 값이면 없는 것으로
    }
  }

  Future<void> save(String userId, LlmConfig c) => _prefs.setString(keyOf(userId), jsonEncode(c.toJson()));

  Future<void> clear(String userId) => _prefs.remove(keyOf(userId));
}
