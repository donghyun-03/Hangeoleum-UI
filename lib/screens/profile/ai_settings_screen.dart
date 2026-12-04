// AI 연결 (BYOK) — 사용자가 자기 AI 키를 넣어서 STAR 정리·준비도·활동 추천·경험 리포트·자기소개서를 돌려요.
//  - 서비스: BAZE / OpenAI / Gemini / 직접 입력(OpenAI 방식 chat/completions 주소)
//  - 키는 이 기기에만 저장 (data/byok_store.dart). 한걸음 서버에는 올리지 않아요.
//  - '연결 확인'은 아주 짧은 질문 하나를 보내서 키·모델이 맞는지 봐요.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/llm_client.dart';
import '../../services/llm_config.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

class AiSettingsScreen extends StatefulWidget {
  const AiSettingsScreen({super.key});

  @override
  State<AiSettingsScreen> createState() => _AiSettingsScreenState();
}

class _AiSettingsScreenState extends State<AiSettingsScreen> {
  late LlmProvider _provider;
  late final TextEditingController _endpoint;
  late final TextEditingController _model;
  late final TextEditingController _key;
  bool _hideKey = true;
  bool _busy = false;
  String? _message;
  bool _ok = false;
  List<String>? _models;

  @override
  void initState() {
    super.initState();
    final mine = context.read<AppState>().myLlm;
    _provider = mine?.provider ?? LlmProvider.baze;
    _endpoint = TextEditingController(text: mine?.endpoint ?? llmPresets[_provider]!.endpoint);
    _model = TextEditingController(text: mine?.model ?? '');
    _key = TextEditingController(text: mine?.apiKey ?? '');
  }

  @override
  void dispose() {
    _endpoint.dispose();
    _model.dispose();
    _key.dispose();
    super.dispose();
  }

  LlmConfig get _config => LlmConfig(
        provider: _provider,
        endpoint: (_provider == LlmProvider.custom ? _endpoint.text : llmPresets[_provider]!.endpoint).trim(),
        model: _model.text.trim(),
        apiKey: _key.text.trim(),
      );

  void _pickProvider(LlmProvider p) {
    if (p == _provider) return;
    setState(() {
      _provider = p;
      if (p != LlmProvider.custom) _endpoint.text = llmPresets[p]!.endpoint;
      _model.clear(); // 서비스마다 모델 이름이 달라요
      _models = null;
      _message = null;
    });
  }

  void _show(String message, {required bool ok}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _ok = ok;
      _busy = false;
    });
  }

  Future<void> _loadModels() async {
    final c = _config;
    final keyProblem = c.apiKey.isEmpty ? '키를 먼저 넣어 주세요.' : endpointProblem(c.endpoint);
    if (keyProblem != null) return _show(keyProblem, ok: false);
    setState(() => _busy = true);
    try {
      final models = await LlmClient(config: c).listModels();
      if (!mounted) return;
      setState(() {
        _models = models;
        _busy = false;
        _message = models.isEmpty ? '모델 목록이 비어 있어요. 모델 이름을 직접 넣어 주세요.' : '모델 ${models.length}개를 불러왔어요. 하나를 눌러 고르세요.';
        _ok = models.isNotEmpty;
      });
    } on LlmException catch (e) {
      _show(e.message, ok: false);
    } catch (e) {
      _show('모델 목록을 불러오지 못했어요. 모델 이름을 직접 넣어 주세요.', ok: false);
    }
  }

  Future<void> _check() async {
    final c = _config;
    if (c.problem case final p?) return _show(p, ok: false);
    setState(() => _busy = true);
    try {
      await LlmClient(config: c).ping();
      _show('연결됐어요. ${c.label} · ${c.model} 로 답을 받았어요. 저장하면 이 키로 AI 를 써요.', ok: true);
    } on LlmException catch (e) {
      _show(e.message, ok: false);
    } catch (e) {
      _show('연결하지 못했어요. 주소·키·모델을 확인해 주세요.', ok: false);
    }
  }

  Future<void> _save() async {
    final state = context.read<AppState>();
    setState(() => _busy = true);
    final err = await state.saveMyLlm(_config);
    if (!mounted) return;
    if (err != null) return _show(err, ok: false);
    setState(() => _busy = false);
    showToast(context, '저장했어요. 이제 내 키로 AI 를 써요.');
    Navigator.maybePop(context);
  }

  Future<void> _clear() async {
    final state = context.read<AppState>();
    await state.clearMyLlm();
    if (!mounted) return;
    setState(() {
      _key.clear();
      _model.clear();
      _models = null;
      _message = null;
    });
    showToast(context, '이 기기에서 내 AI 키를 지웠어요.');
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final preset = llmPresets[_provider]!;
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
            '키는 이 기기(휴대폰·브라우저)에만 저장되고 한걸음 서버에는 올라가지 않아요. 사용 요금은 키 주인 계정에 나와요.',
            style: AppText.small,
          ),
          const SectionTitle('AI 서비스'),
          ChipWrap(
            children: [
              for (final p in LlmProvider.values)
                SelectChip(
                  key: ValueKey('provider-${p.name}'),
                  label: llmPresets[p]!.label,
                  selected: p == _provider,
                  onTap: () => _pickProvider(p),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (_provider == LlmProvider.custom)
            LabeledField(
              label: '주소 (OpenAI 방식 chat/completions)',
              hint: 'https://…/v1/chat/completions',
              controller: _endpoint,
              keyboardType: TextInputType.url,
            )
          else
            Text('주소: ${preset.endpoint}', style: AppText.caption),
          const SizedBox(height: 12),
          LabeledField(
            key: const ValueKey('ai-key'),
            label: 'API 키',
            hint: preset.keyHint,
            controller: _key,
            obscure: _hideKey,
            suffix: IconButton(
              tooltip: _hideKey ? '키 보기' : '키 가리기',
              icon: Icon(_hideKey ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18),
              onPressed: () => setState(() => _hideKey = !_hideKey),
            ),
          ),
          const SizedBox(height: 12),
          LabeledField(
            key: const ValueKey('ai-model'),
            label: '모델',
            hint: preset.modelHint,
            controller: _model,
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: AppButton(
              label: '모델 목록 불러오기',
              icon: Icons.list_alt,
              variant: ButtonVariant.outline,
              small: true,
              expand: false,
              onPressed: _busy ? null : _loadModels,
            ),
          ),
          if (_models case final models? when models.isNotEmpty) ...[
            const SizedBox(height: 10),
            ChipWrap(
              children: [
                for (final m in models.take(40))
                  SelectChip(
                    label: m,
                    selected: m == _model.text.trim(),
                    onTap: () => setState(() => _model.text = m),
                  ),
              ],
            ),
          ],
          if (_message case final msg?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                msg,
                key: const ValueKey('ai-message'),
                style: TextStyle(fontSize: 12.5, color: _ok ? AppColors.greenDark : AppColors.red),
              ),
            ),
          const SizedBox(height: 20),
          AppButton(
            label: _busy ? '확인 중…' : '연결 확인',
            variant: ButtonVariant.outline,
            onPressed: _busy ? null : _check,
          ),
          const SizedBox(height: 8),
          AppButton(
            key: const ValueKey('ai-save'),
            label: '저장',
            onPressed: _busy ? null : _save,
          ),
          if (mine != null) ...[
            const SizedBox(height: 8),
            AppButton(
              label: '이 기기에서 내 키 지우기',
              variant: ButtonVariant.ghost,
              onPressed: _busy ? null : _clear,
            ),
          ],
          const SizedBox(height: 16),
          Text(
            '공용 PC 에서는 다 쓰고 나서 꼭 지워 주세요. 웹에서는 일부 서비스가 브라우저에서 바로 부르는 것을 막을 수 있어요. '
            '그럴 때는 다른 서비스를 고르거나 휴대폰 앱에서 써 주세요.',
            style: AppText.caption,
          ),
        ],
      ),
    );
  }
}
