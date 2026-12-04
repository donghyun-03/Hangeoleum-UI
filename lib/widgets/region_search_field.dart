// 지역 검색해서 고르기 — 회원가입·내 정보 수정에서 씁니다.
// '구미', '경북 안동', '강남' 처럼 치면 바로 목록이 나오고, 누르면 '경상북도 구미시' 처럼 저장돼요.
// 고르지 않고 칸을 벗어나면 원래 값으로 돌아가요. (친 글자가 그대로 주소가 되지 않게)
import 'package:flutter/material.dart';

import '../data/regions.dart';
import '../theme/app_theme.dart';

class RegionSearchField extends StatefulWidget {
  const RegionSearchField({
    super.key,
    required this.onChanged,
    this.initialValue = '',
    this.maxResults = 8,
  });

  /// 고른 지역 ('경상북도 구미시'). 지우면 ''
  final ValueChanged<String> onChanged;
  final String initialValue;
  final int maxResults;

  @override
  State<RegionSearchField> createState() => _RegionSearchFieldState();
}

class _RegionSearchFieldState extends State<RegionSearchField> {
  late final TextEditingController _ctrl = TextEditingController(text: widget.initialValue);
  final FocusNode _focus = FocusNode();
  late String _selected = widget.initialValue.trim();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  void _onFocus() {
    if (!mounted) return;
    // 목록에서 고르지 않고 나가면 고른 값으로 되돌림
    if (!_focus.hasFocus && _ctrl.text.trim() != _selected) _ctrl.text = _selected;
    setState(() {});
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _focus.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  void _pick(String region) {
    setState(() {
      _selected = region;
      _ctrl.text = region;
      _ctrl.selection = TextSelection.collapsed(offset: region.length);
    });
    _focus.unfocus();
    widget.onChanged(region);
  }

  void _clear() {
    setState(() {
      _ctrl.clear();
      _selected = '';
    });
    widget.onChanged('');
  }

  @override
  Widget build(BuildContext context) {
    final query = _ctrl.text.trim();
    final searching = _focus.hasFocus && query.isNotEmpty && query != _selected;
    final results = searching ? searchRegions(query).take(widget.maxResults).toList() : const <String>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('region-search'),
          controller: _ctrl,
          focusNode: _focus,
          textInputAction: TextInputAction.search,
          style: const TextStyle(fontSize: 14),
          onChanged: (v) {
            if (v.trim().isEmpty && _selected.isNotEmpty) {
              _clear();
            } else {
              setState(() {});
            }
          },
          // 엔터를 누르면 맨 위 결과를 고릅니다
          onSubmitted: (_) {
            if (results.isNotEmpty) _pick(results.first);
          },
          decoration: InputDecoration(
            hintText: '지역 검색 (예: 구미, 경북 안동, 강남)',
            prefixIcon: const Icon(Icons.search, size: 20, color: AppColors.subtle),
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    tooltip: '지우기',
                    icon: const Icon(Icons.close, size: 18, color: AppColors.subtle),
                    onPressed: _clear,
                  ),
          ),
        ),
        if (searching) ...[
          const SizedBox(height: 6),
          if (results.isEmpty)
            Text('"$query" 이(가) 들어간 지역이 없어요. 시·군·구 이름으로 찾아 보세요.', style: AppText.caption)
          else
            // 목록을 누르는 동안 입력 칸이 포커스를 잃지 않게 (TextFieldTapRegion)
            TextFieldTapRegion(
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.line),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Column(
                  children: [
                    for (final r in results)
                      InkWell(
                        key: ValueKey('region-$r'),
                        onTap: () => _pick(r),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                          child: Row(
                            children: [
                              const Icon(Icons.place_outlined, size: 16, color: AppColors.subtle),
                              const SizedBox(width: 8),
                              Expanded(child: Text(r, style: AppText.body.copyWith(fontSize: 14))),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ] else if (_selected.isNotEmpty && !isKnownRegion(_selected)) ...[
          const SizedBox(height: 6),
          Text('예전 방식으로 적은 주소예요. 검색해서 다시 골라 주면 지역 맞춤 추천에 쓰여요.', style: AppText.caption),
        ],
      ],
    );
  }
}
