// AI 연결 (BYOK) — 사용자가 자기 AI 키만 넣으면 STAR 정리·준비도·활동 추천·경험 리포트·자기소개서를 그 키로 돌려요.
//  - 키 모양으로 서비스를 알아보고(Gemini AIza… / OpenAI sk-… / 그 밖 BAZE), 모델도 알아서 골라요 (services/llm_connect.dart)
//  - 처음 쓰는 사람에게는 Gemini 무료 키 받는 법을 안내해요
//  - 고급 설정: 모델 바꾸기, 다른 서비스 주소 직접 넣기 (OpenAI 방식 chat/completions)
//  - 키는 이 기기에만 저장 (data/byok_store.dart). 한걸음 서버에는 올리지 않아요.
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/llm_client.dart';
import '../../services/llm_config.dart';
import '../../services/llm_connect.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

/// Gemini 무료 키 받는 곳 (Google AI Studio)
const geminiKeyUrl = 'https://aistudio.google.com/apikey';

class AiSettingsScreen extends StatefulWidget {
  const AiSettingsScreen({super.key, this.httpClient});

  /// 테스트에서 가짜 서버를 넣을 때만
  final http.Client? httpClient;

  @override
  State<AiSettingsScreen> createState() => _AiSettingsScreenState();
}

class _AiSettingsScreenState extends State<AiSettingsScreen> {
  late final TextEditingController _key;
  late final TextEditingController _model;
  late final TextEditingController _endpoint;
  bool _hideKey = true;
  bool _busy = false;
  String? _message;
  bool _ok = false;
  List<String> _models = const [];

  @override
  void initState() {
    super.initState();
    final mine = context.read<AppState>().myLlm;
    _key = TextEditingController(text: mine?.apiKey ?? '');
    _model = TextEditingController(text: mine?.model ?? '');
    _endpoint = TextEditingController(text: mine?.provider == LlmProvider.custom ? mine!.endpoint : '');
  }

  @override
  void dispose() {
    _key.dispose();
    _model.dispose();
    _endpoint.dispose();
    super.dispose();
  }

  void _show(String message, {required bool ok}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _ok = ok;
      _busy = false;
    });
  }

  Future<void> _openKeyPage() async {
    final ok = await launchUrl(Uri.parse(geminiKeyUrl), mode: LaunchMode.externalApplication);
    if (!ok && mounted) showToast(context, '링크를 열지 못했어요. $geminiKeyUrl 로 들어가 주세요');
  }

  /// 연결하기: 서비스·모델을 알아서 찾고, 답이 오면 저장
  Future<void> _connect() async {
    final state = context.read<AppState>();
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final r = await connectLlm(
        _key.text,
        model: _model.text,
        endpoint: _endpoint.text,
        client: widget.httpClient,
      );
      final err = await state.saveMyLlm(r.config);
      if (!mounted) return;
      if (err != null) return _show(err, ok: false);
      setState(() {
        _models = r.models;
        _model.text = r.config.model;
      });
      _show('연결됐어요. ${r.config.label} · ${r.config.model} 로 AI 를 써요.', ok: true);
      showToast(context, 'AI 를 연결했어요');
    } on LlmException catch (e) {
      _show(e.message, ok: false);
    } catch (_) {
      _show('연결하지 못했어요. 키를 확인하고 다시 해 주세요.', ok: false);
    }
  }

  Future<void> _clear() async {
    final state = context.read<AppState>();
    await state.clearMyLlm();
    if (!mounted) return;
    setState(() {
      _key.clear();
      _model.clear();
      _endpoint.clear();
      _models = const [];
      _message = null;
    });
    showToast(context, '이 기기에서 내 AI 키를 지웠어요.');
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final mine = state.myLlm;

    return Scaffold(
      appBar: AppBar(title: const Text('AI 연결')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          AppCard(
            color: AppColors.bg,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('지금 쓰는 AI', style: AppText.small.copyWith(fontSize: 12)),
                const SizedBox(height: 4),
                Text(state.aiSourceLabel, key: const ValueKey('ai-source'), style: AppText.bodyBold),
                if (mine != null) ...[
                  const SizedBox(height: 4),
                  Text('저장된 키: ${mine.maskedKey}', style: AppText.caption),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '내 AI 키를 넣으면 STAR 정리 · 준비도 · 활동 추천 · 경험 리포트 · 자기소개서를 그 키로 돌려요. '
            '키는 이 기기(휴대폰·브라우저)에만 저장되고 한걸음 서버에는 올라가지 않아요.',
            style: AppText.small,
          ),

          // 처음 쓰는 사람: Gemini 무료 키
          if (mine == null) ...[
            const SectionTitle('키가 없다면: Gemini 무료 키 받기'),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (i, step) in const [
                    '아래 버튼으로 Google AI Studio 에 들어가 구글 계정으로 로그인해요.',
                    '"API 키 만들기(Create API key)"를 눌러요. 카드 등록 없이 무료로 만들 수 있어요.',
                    '만들어진 키(AIza 로 시작)를 복사해서 아래 칸에 붙여 넣고 "연결하기"를 눌러요.',
                  ].indexed) ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${i + 1}.', style: AppText.bodyBold.copyWith(fontSize: 13)),
                        const SizedBox(width: 6),
                        Expanded(child: Text(step, style: AppText.small)),
                      ],
                    ),
                    const SizedBox(height: 6),
                  ],
                  const SizedBox(height: 4),
                  AppButton(
                    key: const ValueKey('ai-get-key'),
                    label: 'Google AI Studio 에서 무료 키 받기',
                    icon: Icons.open_in_new,
                    variant: ButtonVariant.outline,
                    small: true,
                    onPressed: _openKeyPage,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '무료 키는 하루·분당 사용 횟수에 한도가 있어요. 한걸음은 AI 를 필요할 때만 불러서 보통은 넉넉해요. '
                    'ChatGPT·Gemini 앱 구독과는 별개라서, 구독만으로는 키가 생기지 않아요.',
                    style: AppText.caption,
                  ),
                ],
              ),
            ),
          ],

          const SectionTitle('내 AI 키'),
          LabeledField(
            key: const ValueKey('ai-key'),
            hint: 'Gemini(AIza…) · OpenAI(sk-…) · BAZE 키',
            controller: _key,
            obscure: _hideKey,
            suffix: IconButton(
              tooltip: _hideKey ? '키 보기' : '키 가리기',
              icon: Icon(_hideKey ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18),
              onPressed: () => setState(() => _hideKey = !_hideKey),
            ),
          ),
          const SizedBox(height: 6),
          Text('서비스와 모델은 키를 보고 알아서 골라요.', style: AppText.caption),
          if (_message case final msg?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                msg,
                key: const ValueKey('ai-message'),
                style: TextStyle(fontSize: 12.5, color: _ok ? AppColors.greenDark : AppColors.red),
              ),
            ),
          const SizedBox(height: 16),
          AppButton(
            key: const ValueKey('ai-connect'),
            label: _busy ? '연결하는 중…' : (mine == null ? '연결하기' : '다시 연결하기'),
            onPressed: _busy ? null : _connect,
          ),
          if (mine != null) ...[
            const SizedBox(height: 8),
            AppButton(
              label: '이 기기에서 내 키 지우기',
              variant: ButtonVariant.ghost,
              onPressed: _busy ? null : _clear,
            ),
          ],

          // 고급 설정: 모델 바꾸기 · 다른 서비스 주소
          const SizedBox(height: 8),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: const ValueKey('ai-advanced'),
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 8),
              title: Text('고급 설정 (모델 · 다른 서비스 주소)', style: AppText.small),
              children: [
                LabeledField(
                  key: const ValueKey('ai-model'),
                  label: '모델 (비우면 알아서)',
                  hint: '예: gemini-2.5-flash, gpt-4o-mini',
                  controller: _model,
                ),
                if (_models.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ChipWrap(
                    children: [
                      for (final m in _models.take(30))
                        SelectChip(
                          label: m,
                          selected: m == _model.text.trim(),
                          onTap: () => setState(() => _model.text = m),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text('모델을 바꾼 뒤 "다시 연결하기"를 누르면 적용돼요.', style: AppText.caption),
                ],
                const SizedBox(height: 12),
                LabeledField(
                  key: const ValueKey('ai-endpoint'),
                  label: '주소 (다른 서비스를 쓸 때만)',
                  hint: 'https://…/v1/chat/completions',
                  controller: _endpoint,
                  keyboardType: TextInputType.url,
                ),
                const SizedBox(height: 4),
                Text('OpenAI 방식(chat/completions)을 지원하는 서비스면 돼요. 비우면 키를 보고 알아서 정해요.', style: AppText.caption),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '사용 요금은 키 주인 계정에 나와요. 공용 PC 에서는 다 쓰고 나서 꼭 지워 주세요. '
            '웹에서는 일부 서비스가 브라우저에서 바로 부르는 것을 막을 수 있어요.',
            style: AppText.caption,
          ),
        ],
      ),
    );
  }
}
