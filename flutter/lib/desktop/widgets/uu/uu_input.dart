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
              // 底部留出 0.6em 的内边距，让输入区整体重心上移 0.3em。
              //
              // 原因：雅黑等中文字体的 ascent 远大于 descent，行盒中心比
              // 字形 ink 中心高；而 EditableText 又是按行盒居中摆放的，
              // 结果字形（以及光标）一起落在框中心下方约 0.3em 处。
              // 这里不给 TextField 加 Transform，改用对称性更安全的 Padding：
              // 输入区高度减少 0.6em 后仍然在剩余空间里居中，
              // 视觉中心正好上移 0.3em，且不会把文字放到半像素位置上发虚。
              child: Padding(
                padding: EdgeInsets.only(bottom: widget.fontSize * 0.6),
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
                  // 行高保持字体默认（雅黑约 1.32em）。
                  //
                  // 之前把 height 锁成 1.0 会把行盒压到和字号等高，中文字形
                  // ink 会从行盒顶部溢出、整体偏上；而光标是按行盒整高画的，
                  // 于是就出现「光标比文字低一截、两者对不齐」。
                  // 用字体自带行高时行盒比字形略宽，字形落在中间，光标上下
                  // 各露出一点点，这才是正常观感。
                  style: TextStyle(
                    fontSize: widget.fontSize,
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
