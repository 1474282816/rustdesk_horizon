import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/uu_theme.dart';

/// UU 风格的单行输入框。
///
/// 为什么不用裸 TextField：全局 `inputDecorationTheme` 里设了
/// `filled + OutlineInputBorder`，直接放 TextField 会自带一圈内边框，
/// 再套一层带边框的 Container 就变成「双边框」；聚焦/悬停时
/// 主题的 focusedBorder（品牌蓝）还会盖出来，看着很脏。
///
/// 这里的做法是：边框和底色全部由外层 Container 画，内部 TextField
/// 的四种 border 全部置空、filled 关掉，这样就只有一个框。
/// 高度也由外层固定，靠 [textAlignVertical] 居中，避免
/// TextField 的固有高度和旁边按钮对不齐。
class UuTextField extends StatefulWidget {
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? hintText;
  final Widget? prefix;
  final Widget? suffix;

  /// 控件总高度。和同一行的按钮保持一致，避免高低不齐。
  final double height;
  final double fontSize;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final List<TextInputFormatter>? inputFormatters;
  final TextInputType? keyboardType;
  final bool obscureText;
  final bool readOnly;
  final int? maxLength;
  final bool enabled;

  const UuTextField({
    Key? key,
    this.controller,
    this.focusNode,
    this.hintText,
    this.prefix,
    this.suffix,
    this.height = 40,
    this.fontSize = UuTheme.fontBody,
    this.onChanged,
    this.onSubmitted,
    this.inputFormatters,
    this.keyboardType,
    this.obscureText = false,
    this.readOnly = false,
    this.maxLength,
    this.enabled = true,
  }) : super(key: key);

  @override
  State<UuTextField> createState() => _UuTextFieldState();
}

class _UuTextFieldState extends State<UuTextField> {
  bool _hovering = false;
  bool _focused = false;
  FocusNode? _ownFocusNode;

  FocusNode get _focusNode =>
      widget.focusNode ?? (_ownFocusNode ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _ownFocusNode?.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (!mounted) return;
    setState(() => _focused = _focusNode.hasFocus);
  }

  @override
  Widget build(BuildContext context) {
    final p = UuPalette.of(context);
    // 边框优先级：聚焦（品牌蓝）> 常态（浅灰）。
    // 悬停不再把边框染成蓝色（用户反馈「鼠标一上去就变蓝」很跳），
    // 改成只换底色，靠底色变化给反馈。
    final borderColor = !widget.enabled
        ? p.borderLight
        : _focused
            ? p.brand
            : p.border;
    final bgColor =
        (!widget.enabled) ? p.sidebarBg : (_hovering && !_focused) ? p.hoverBg : p.panel;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: Container(
        height: widget.height,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: UuTheme.borderRadiusContainer,
          border: Border.all(color: borderColor),
        ),
        child: Row(
          children: [
            if (widget.prefix != null) ...[
              widget.prefix!,
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Transform.translate(
                // 中文字形微调。
                //
                // 即使把行高钉成 1.0（见下方 style），雅黑的实际字形 ink
                // 仍落在基线偏上的位置，实测 40px 框里文字中心比框中心低
                // 约 2px，跟字号大致成比例；另外当（高度 - 字号）是奇数时，
                // 居中点会落在半像素上，栅格化后整体再偏下 0.5px，一并补掉。
                offset: Offset(
                  0,
                  -widget.fontSize * 0.2 -
                      ((widget.height - widget.fontSize) % 2 == 1 ? 0.5 : 0),
                ),
                child: TextField(
                controller: widget.controller,
                focusNode: _focusNode,
                onChanged: widget.onChanged,
                onSubmitted: widget.onSubmitted,
                inputFormatters: widget.inputFormatters,
                keyboardType: widget.keyboardType,
                obscureText: widget.obscureText,
                readOnly: widget.readOnly,
                enabled: widget.enabled,
                maxLength: widget.maxLength,
                maxLines: 1,
                textAlignVertical: TextAlignVertical.center,
                // 行高钉死成 1.0：
                //
                // 默认行高是 fontSize × 字体行高系数（雅黑约 1.32），多出来的
                // 空间按字体 metrics 分配，中文的 ascent 远大于 descent，
                // 于是字形中心比行盒中心低 3-5px。固定高度的框里看起来就是
                // 「placeholder 没垂直居中」。
                //
                // height: 1.0 会把 ascent/descent 等比缩放到总和 = fontSize，
                // 此时字形中心正好落在行盒正中（0.88 - 0.38 = 0.5），
                // isCollapsed 再把行盒高度直接作为输入区高度，居中即成立。
                style: TextStyle(
                  fontSize: widget.fontSize,
                  height: 1.0,
                  color: p.textPrimary,
                ),
                cursorColor: p.brand,
                cursorWidth: 1.4,
                decoration: InputDecoration(
                  isDense: true,
                  isCollapsed: true,
                  filled: false,
                  counterText: '',
                  hintText: widget.hintText,
                  hintStyle: TextStyle(
                    fontSize: widget.fontSize,
                    height: 1.0,
                    color: p.textPlaceholder,
                  ),
                  // 四种状态全部置空：边框由外层 Container 负责，
                  // 不这么做会继承全局主题再画一圈
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  errorBorder: InputBorder.none,
                  focusedErrorBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
              ).workaroundFreezeLinuxMint(),
              ),
            ),
            if (widget.suffix != null) ...[
              const SizedBox(width: 6),
              widget.suffix!,
            ],
          ],
        ),
      ),
    );
  }
}
