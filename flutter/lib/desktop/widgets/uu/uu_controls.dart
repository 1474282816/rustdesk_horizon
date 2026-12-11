import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/uu_theme.dart';

/// CrossDesk 风格的通用控件。
///
/// 设计取自 CrossDesk 桌面端（docs/images/desktop-settings-zh.png）：
/// - 大圆角卡片承载一组设置，卡片之间留 16~20 的呼吸感
/// - 卡片内一行一个设置项，行高 48，左右 16 内边距，行间用发丝线分隔
/// - 主操作只有一个实心蓝色按钮，其余是描边/文字按钮
/// - 分段控件是「胶囊轨道 + 实心滑块」，比一排单选框更容易扫读
///
/// 颜色全部走 [UuPalette]，深浅两套主题都能直接用。
class UuCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;

  const UuCard({
    Key? key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(vertical: 6),
    this.margin,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final p = UuPalette.of(context);
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: UuTheme.borderRadiusCard,
        border: Border.all(color: p.borderLight),
      ),
      child: child,
    );
  }
}

/// 卡片标题：字号比正文大一档，右侧可挂「了解更多 / 状态」之类的后缀。
class UuSectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;

  const UuSectionHeader({
    Key? key,
    required this.title,
    this.subtitle,
    this.trailing,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final p = UuPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          UuTheme.spaceLg, 12, UuTheme.spaceMd, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: UuTheme.sectionTitle(p.textPrimary)),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle!,
                      style: TextStyle(
                        fontSize: UuTheme.fontCaption,
                        color: p.textTertiary,
                        height: 1.35,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: UuTheme.spaceSm),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// 一行设置项。左侧可选图标，右侧放开关/下拉/按钮。
class UuSettingRow extends StatefulWidget {
  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool dense;

  const UuSettingRow({
    Key? key,
    required this.title,
    this.subtitle,
    this.icon,
    this.trailing,
    this.onTap,
    this.dense = false,
  }) : super(key: key);

  @override
  State<UuSettingRow> createState() => _UuSettingRowState();
}

class _UuSettingRowState extends State<UuSettingRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = UuPalette.of(context);
    final enabled = widget.onTap != null;
    final row = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: UuTheme.spaceLg,
        vertical: widget.dense ? 8 : 11,
      ),
      child: Row(
        children: [
          if (widget.icon != null) ...[
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: p.hoverBg,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(widget.icon, size: 17, color: p.textSecondary),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.title,
                  style: TextStyle(
                    fontSize: UuTheme.fontBody,
                    color: enabled || widget.trailing != null
                        ? p.textPrimary
                        : p.textTertiary,
                    height: 1.3,
                  ),
                ),
                if (widget.subtitle != null && widget.subtitle!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      widget.subtitle!,
                      style: TextStyle(
                        fontSize: UuTheme.fontCaption,
                        color: p.textTertiary,
                        height: 1.35,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (widget.trailing != null) ...[
            const SizedBox(width: UuTheme.spaceMd),
            widget.trailing!,
          ],
        ],
      ),
    );
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          color: _hover && enabled ? p.hoverBg.withOpacity(0.5) : Colors.transparent,
          child: row,
        ),
      ),
    );
  }
}

/// 行间发丝线。放在两个 [UuSettingRow] 之间，两端留出与文字对齐的缩进。
class UuRowDivider extends StatelessWidget {
  final double indent;
  const UuRowDivider({Key? key, this.indent = UuTheme.spaceLg}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final p = UuPalette.of(context);
    return Padding(
      padding: EdgeInsets.only(left: indent, right: indent),
      child: Container(height: 1, color: p.divider),
    );
  }
}

/// 开关行：整行可点，点击等同切换。
class UuSwitchRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool dense;

  const UuSwitchRow({
    Key? key,
    required this.title,
    this.subtitle,
    this.icon,
    required this.value,
    this.onChanged,
    this.dense = false,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return UuSettingRow(
      title: title,
      subtitle: subtitle,
      icon: icon,
      dense: dense,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      trailing: Switch(
        value: value,
        onChanged: onChanged,
      ),
    );
  }
}

/// 胶囊分段控件。泛型承载业务枚举，宽度均分。
class UuSegmented<T> extends StatelessWidget {
  final List<UuSegment<T>> segments;
  final T groupValue;
  final ValueChanged<T>? onChanged;

  const UuSegmented({
    Key? key,
    required this.segments,
    required this.groupValue,
    this.onChanged,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final p = UuPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: p.sidebarBg,
        borderRadius: UuTheme.borderRadiusPill,
        border: Border.all(color: p.borderLight),
      ),
      child: Row(
        children: segments.map((s) {
          final selected = s.value == groupValue;
          return Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onChanged == null || selected
                  ? null
                  : () => onChanged!(s.value),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeOut,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? p.brand : Colors.transparent,
                  borderRadius: BorderRadius.circular(UuTheme.radiusPill - 3),
                ),
                child: Text(
                  s.label,
                  style: TextStyle(
                    fontSize: UuTheme.fontBody - 1,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected
                        ? Colors.white
                        : (onChanged == null
                            ? p.textPlaceholder
                            : p.textSecondary),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class UuSegment<T> {
  final T value;
  final String label;
  const UuSegment(this.value, this.label);
}

/// 主按钮（实心品牌蓝）。同一屏只出现一个。
class UuPrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool expand;

  const UuPrimaryButton({
    Key? key,
    required this.label,
    this.onPressed,
    this.icon,
    this.expand = false,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final p = UuPalette.of(context);
    final enabled = onPressed != null;
    final child = Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: UuTheme.spaceLg),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: enabled ? p.brand : p.border,
        borderRadius: UuTheme.borderRadiusPill,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: Colors.white),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: const TextStyle(
              fontSize: UuTheme.fontBody,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: expand ? SizedBox(width: double.infinity, child: child) : child,
      ),
    );
  }
}

/// 次要按钮（描边）。
class UuGhostButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  const UuGhostButton({
    Key? key,
    required this.label,
    this.onPressed,
    this.icon,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final p = UuPalette.of(context);
    return MouseRegion(
      cursor: onPressed != null
          ? SystemMouseCursors.click
          : MouseCursor.defer,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: UuTheme.borderRadiusPill,
            border: Border.all(color: p.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon,
                    size: 15,
                    color: onPressed != null
                        ? p.textSecondary
                        : p.textPlaceholder),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: UuTheme.fontBody - 1,
                  color: onPressed != null ? p.textPrimary : p.textPlaceholder,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
