import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/diagnosis_data.dart';
import '../../models/diagnosis_profile.dart';
import '../../router/main_tabs.dart';
import '../../router/routes.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/job_search_field.dart';

class DiagnosisScreen extends StatefulWidget {
  const DiagnosisScreen({super.key});

  @override
  State<DiagnosisScreen> createState() => _DiagnosisScreenState();
}

class _DiagnosisScreenState extends State<DiagnosisScreen> {
  final Map<String, String> _answers = {};
  final List<(bool fromMe, String text)> _msgs = [];
  final ScrollController _scroll = ScrollController();
  final TextEditingController _textCtrl = TextEditingController();

  double _topFadeStrength = 0.0;
  bool _isTyping = true;

  List<SlotQuestion> get _visible => visibleQuestions(_answers);
  int get _idx => _answers.length;
  int get _total => _visible.length;
  bool get _done => _idx >= _total;

  SlotQuestion? get _current {
    final questions = _visible;
    if (_idx >= questions.length) return null;
    return questions[_idx];
  }

  double get _progressRatio {
    if (_total == 0) return 0.0;
    if (_done) return 1.0;
    return (_idx / _total).clamp(0.0, 1.0);
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _playInitialMessages();
  }

  Future<void> _playInitialMessages() async {
    final first = kDiagnosisQuestions.first;
    await _enqueueAiMessages([
      '안녕하세요! 저는 한걸음 도우미예요.\n정답은 없으니 편하게 이야기해 주세요.',
      if (first.introText != null) first.introText!,
      first.questionText,
    ]);
  }

  Future<void> _enqueueAiMessages(List<String> messages) async {
    if (!mounted) return;
    setState(() => _isTyping = true);

    for (int i = 0; i < messages.length; i++) {
      final msg = messages[i];
      final prevLen = i == 0 ? 10 : messages[i - 1].length;
      final delayMs = i == 0 ? 550 : (750 + prevLen * 16).clamp(800, 1250);

      await Future.delayed(Duration(milliseconds: delayMs));
      if (!mounted) return;

      setState(() {
        _msgs.add((false, msg));
      });
      _scrollToBottom();
    }

    await Future.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    setState(() => _isTyping = false);
    _scrollToBottom();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final nextStrength = (_scroll.offset / 32.0).clamp(0.0, 1.0);
    if ((nextStrength - _topFadeStrength).abs() > 0.02) {
      setState(() {
        _topFadeStrength = nextStrength;
      });
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients && _scroll.position.maxScrollExtent > 0) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _textCtrl.dispose();
    super.dispose();
  }

  /// [shown] 은 말풍선에 보일 문장입니다. (직접 입력을 건너뛰면 값은 빈 문자열)
  Future<void> _answer(String option, {String? shown}) async {
    if (_done || _isTyping) return;

    final question = _current;
    if (question == null) return;

    setState(() {
      _answers[question.slotKey] = option;
      _msgs.add((true, shown ?? option));
      _isTyping = true;
    });
    _textCtrl.clear();
    _scrollToBottom();

    final nextAiMsgs = <String>[];
    final response = question.getResponseMessage(option);
    if (response != null) {
      nextAiMsgs.add(response);
    }

    if (_done) {
      nextAiMsgs.add('이야기 나눠줘서 고마워요! 나에게 맞는 첫 걸음을 준비했어요. 🌱');
    } else {
      final nextQuestion = _current;

      if (nextQuestion != null) {
        if (nextQuestion.introText != null) {
          nextAiMsgs.add(nextQuestion.introText!);
        }
        nextAiMsgs.add(nextQuestion.questionText);
      }
    }

    await _enqueueAiMessages(nextAiMsgs);
  }

  void _finish() {
    final profile = DiagnosisProfile(
      Map.of(_answers),
      completedAt: DateTime.now(),
    );

    final state = context.read<AppState>();
    state.saveDiagnosis(profile);
    state.updateUser((u) => u.copyWith(
          diagnosed: true,
          currentStep: 1,
          interests: profile.interests.isEmpty
              ? u.interests
              : profile.interests,
        ));

    context.read<MainTabs>().go(MainTab.home);
    // 학점·어학·첫 기록 입력은 홈의 튜토리얼 박스에서 도와줍니다.
    AppNav.resetTo(context, Routes.main);
  }

  void _skip() {
    final state = context.read<AppState>();
    state.updateUser((u) => u.copyWith(diagnosed: true, currentStep: 1));
    context.read<MainTabs>().go(MainTab.home);
    AppNav.resetTo(context, Routes.main);
  }

  @override
  Widget build(BuildContext context) {
    final percent = (_progressRatio * 100).round();
    final showBottomCta = _done && !_isTyping;

    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(
        title: const Text('알아보기'),
        actions: [
          // 진단을 건너뛰면 기본값으로 시작하고, 홈 튜토리얼 박스에서 다시 할 수 있어요.
          if (!_done)
            TextButton(
              onPressed: _skip,
              child: Text('나중에 하기', style: AppText.caption.copyWith(color: AppColors.muted)),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Text(
                _done ? '완료' : '$percent%',
                style: AppText.caption.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TweenAnimationBuilder<double>(
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOutCubic,
              tween: Tween<double>(end: _progressRatio),
              builder: (context, animatedValue, _) {
                return ProgressLine(
                  value: (animatedValue * 100).round(),
                  total: 100,
                );
              },
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ShaderMask(
                shaderCallback: (Rect bounds) {
                  return LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      AppColors.paper.withValues(alpha: 1.0 - _topFadeStrength),
                      AppColors.paper,
                      AppColors.paper,
                    ],
                    // 상단 페이드 영역을 얇게(8%) 줄여 자연스럽게 처리
                    stops: const [0.0, 0.08, 1.0],
                  ).createShader(bounds);
                },
                blendMode: BlendMode.dstIn,
                child: ListView(
                  controller: _scroll,
                  // 억지 하단 여백 제거 → 말풍선이 쌓이는 만큼만 자연스럽게 스크롤
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 36),
                  children: [
                    Text('한걸음', style: AppText.caption),
                    const SizedBox(height: 12),

                    for (int i = 0; i < _msgs.length; i++)
                      _AnimatedBubble(
                        key: ValueKey('msg_$i'),
                        text: _msgs[i].$2,
                        fromMe: _msgs[i].$1,
                      ),

                    const SizedBox(height: 14),

                    if (!_done && !_isTyping && _current != null)
                      TweenAnimationBuilder<double>(
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOut,
                        tween: Tween<double>(begin: 0.0, end: 1.0),
                        builder: (context, value, child) {
                          return Opacity(
                            opacity: value,
                            child: Transform.translate(
                              offset: Offset(0, (1 - value) * 6),
                              child: child,
                            ),
                          );
                        },
                        child: _current!.jobSearch
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // 직무는 목록에서 검색해서 고릅니다 (관심 분야 직무를 먼저 보여 줌)
                                  JobSearchField(
                                    field: _answers['interest'],
                                    dark: true,
                                    onSelected: (job) => _answer(job),
                                  ),
                                  const SizedBox(height: 8),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: SelectChip(
                                      label: '아직 모르겠어요 · 건너뛰기',
                                      selected: false,
                                      onTap: () => _answer('', shown: '나중에 정할게요'),
                                    ),
                                  ),
                                ],
                              )
                            : _current!.freeText
                            ? _FreeTextInput(
                                controller: _textCtrl,
                                hintText: _current!.hintText,
                                suggestions: _current!.suggestions,
                                onSubmit: (text) => _answer(text),
                                onSkip: () => _answer('', shown: '나중에 정할게요'),
                              )
                            : ChipWrap(
                                children: [
                                  for (final option in _current!.options)
                                    SelectChip(
                                      label: option,
                                      selected: false,
                                      dark: true,
                                      onTap: () => _answer(option),
                                    ),
                                ],
                              ),
                      ),
                  ],
                ),
              ),
            ),

            AnimatedSize(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              child: showBottomCta
                  ? Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                      decoration: BoxDecoration(
                        color: AppColors.paper,
                        border: Border(
                          top: BorderSide(color: AppColors.soft, width: 1),
                        ),
                      ),
                      child: AppButton(
                        label: '진단 완료 · 시작하기',
                        onPressed: _finish,
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

/// 직접 입력 질문(목표 기업·직무 이름)용 입력칸 + 건너뛰기.
class _FreeTextInput extends StatelessWidget {
  const _FreeTextInput({
    required this.controller,
    required this.onSubmit,
    required this.onSkip,
    this.hintText,
    this.suggestions = const [],
  });

  final TextEditingController controller;
  final ValueChanged<String> onSubmit;
  final VoidCallback onSkip;
  final String? hintText;
  final List<String> suggestions;

  void _send() {
    final text = controller.text.trim();
    if (text.isEmpty) return;
    onSubmit(text);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (suggestions.isNotEmpty) ...[
          NameSuggestionChips(controller: controller, names: suggestions, dark: true),
          const SizedBox(height: 10),
        ],
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                autofocus: true,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                decoration: InputDecoration(hintText: hintText),
              ),
            ),
            const SizedBox(width: 8),
            AppButton(
              label: '보내기',
              small: true,
              expand: false,
              onPressed: _send,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: SelectChip(
            label: '아직 모르겠어요 · 건너뛰기',
            selected: false,
            onTap: onSkip,
          ),
        ),
      ],
    );
  }
}

/// 이름 칩 (관심 기업 등) — 누르면 입력칸에 넣고, 다시 누르면 뺍니다. 여러 개는 쉼표로 이어 적어요.
/// 입력칸에 직접 적는 것도 그대로 됩니다. (진단 채팅 · 내 기준 바꾸기에서 같이 씀)
class NameSuggestionChips extends StatelessWidget {
  const NameSuggestionChips({
    super.key,
    required this.controller,
    required this.names,
    this.dark = false,
  });

  final TextEditingController controller;
  final List<String> names;
  final bool dark;

  List<String> get _picked => controller.text
      .split(',')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  void _toggle(String name) {
    final picked = _picked;
    picked.contains(name) ? picked.remove(name) : picked.add(name);
    final text = picked.join(', ');
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final picked = _picked;
        return ChipWrap(
          children: [
            for (final n in names)
              SelectChip(
                label: n,
                selected: picked.contains(n),
                dark: dark,
                onTap: () => _toggle(n),
              ),
          ],
        );
      },
    );
  }
}

class _AnimatedBubble extends StatelessWidget {
  const _AnimatedBubble({
    super.key,
    required this.text,
    required this.fromMe,
  });

  final String text;
  final bool fromMe;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      tween: Tween<double>(begin: 0.0, end: 1.0),
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, (1 - value) * 8),
            child: child,
          ),
        );
      },
      child: Align(
        alignment: fromMe ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          constraints: const BoxConstraints(maxWidth: 300),
          padding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: fromMe ? AppColors.black : AppColors.soft,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(fromMe ? 14 : 4),
              topRight: Radius.circular(fromMe ? 4 : 14),
              bottomLeft: const Radius.circular(14),
              bottomRight: const Radius.circular(14),
            ),
          ),
          child: Text(
            text,
            style: AppText.body.copyWith(
              fontSize: 13.5,
              color: fromMe ? AppColors.paper : AppColors.ink,
            ),
          ),
        ),
      ),
    );
  }
}