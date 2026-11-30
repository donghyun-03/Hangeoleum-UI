// ⚠️ 자리표시 파일입니다. 프로젝트 루트에서 아래 명령을 실행하면 이 파일이 진짜 설정으로 덮어써집니다.
//
//   dart pub global activate flutterfire_cli
//   flutterfire configure        (PowerShell 에서 실행, 한걸음 Firebase 프로젝트 선택)
//
// 덮어쓰기 전까지는 Firebase 연결에 실패하고, 앱은 메모리 모드(샘플 데이터)로 동작합니다.
// 자세한 순서: docs/firebase-setup.md
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform => throw UnsupportedError(
        '아직 Firebase 프로젝트가 연결되지 않았습니다. flutterfire configure 를 실행해 주세요.',
      );
}
