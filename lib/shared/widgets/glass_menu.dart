import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'glass_controls.dart';
import 'glass_physics.dart';

enum GlassMenuSide { top, bottom }

enum GlassMenuAlign { start, end }

/// Growing Liquid Glass menu route faithful to `GlassMenu` (`opening: 'grow'`,
/// `tempo: 'quick'`) in `liquidglass.onemorethink.dev/docs/menu`:
/// - Anchors directly to its trigger button (`anchorRect`) with `sideOffset`.
/// - Pours out of the trigger button along its primary axis (`lead = 1.6`,
///   `follow = 1.4`) in 250ms (`quick`) and shrinks cleanly back into the
///   trigger in 190ms when dismissed.
/// - Frosted `rounded-3xl` (`24px`) glass panel with hairline border and
///   ambient shadow; tapping anywhere outside dismisses cleanly.
class GlassMenuRoute<T> extends PopupRoute<T> {
  final Rect? anchorRect;
  final GlassMenuSide side;
  final GlassMenuAlign align;
  final double sideOffset;
  final double minWidth;
  final double maxWidth;
  final WidgetBuilder builder;
  final String _barrierLabelText;
  final CapturedThemes? capturedThemes;

  GlassMenuRoute({
    required this.anchorRect,
    required this.builder,
    this.side = GlassMenuSide.bottom,
    this.align = GlassMenuAlign.start,
    this.sideOffset = 8.0,
    this.minWidth = 204.0,
    this.maxWidth = 288.0,
    this.capturedThemes,
    String barrierLabel = 'Dismiss menu',
    super.requestFocus = false,
  }) : _barrierLabelText = barrierLabel;

  @override
  Color? get barrierColor => Colors.black.withValues(alpha: 0.06);

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => _barrierLabelText;

  // Quick tempo matching `QUICK.menu` in `engine.ts`: crisp ~250ms open, ~190ms close.
  @override
  Duration get transitionDuration => const Duration(milliseconds: 250);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 190);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final content = builder(context);
    return capturedThemes?.wrap(content) ?? content;
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final screen = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final anchor = anchorRect;

    final openDown = side == GlassMenuSide.bottom;
    final alignEnd = align == GlassMenuAlign.end;

    final double? left;
    final double? right;
    if (anchor != null) {
      if (alignEnd) {
        right = (screen.width - anchor.right).clamp(12.0, screen.width - 12.0);
        left = null;
      } else {
        left = anchor.left.clamp(12.0, screen.width - 12.0);
        right = null;
      }
    } else {
      left = alignEnd ? null : 16.0;
      right = alignEnd ? 16.0 : null;
    }

    final double? top;
    final double? bottom;
    if (anchor != null) {
      if (openDown) {
        top = (anchor.bottom + sideOffset).clamp(
          padding.top + 8.0,
          screen.height - 120.0,
        );
        bottom = null;
      } else {
        bottom = (screen.height - anchor.top + sideOffset).clamp(
          padding.bottom + 12.0,
          screen.height - 120.0,
        );
        top = null;
      }
    } else {
      top = openDown ? padding.top + 64.0 : null;
      bottom = openDown ? null : padding.bottom + 80.0;
    }

    final Alignment origin = Alignment(
      alignEnd ? 1.0 : -1.0,
      openDown ? -1.0 : 1.0,
    );

    final reduced = MediaQuery.disableAnimationsOf(context);
    return Stack(
      children: [
        Positioned(
          left: left,
          right: right,
          top: top,
          bottom: bottom,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: minWidth,
              maxWidth: math.min(maxWidth, screen.width - 24.0),
              maxHeight: screen.height * 0.68,
            ),
            child: reduced
                ? child
                : AnimatedBuilder(
                    animation: animation,
                    builder: (context, inner) {
                      final isClosing =
                          animation.status == AnimationStatus.reverse;
                      final p = Curves.easeOutCubic
                          .transform(animation.value)
                          .clamp(0.0, 1.0);
                      // Exact anisotropic grow from `MENU` in `engine.ts`:
                      // Y (direction menu lies) leads via 1 - (1 - p)^1.6,
                      // X follows via p^1.4, with a hint of spring landing.
                      final py = 1.0 - math.pow(1.0 - p, 1.6).toDouble();
                      final px = math.pow(p, 1.4).toDouble();
                      final sx = glassLerp(0.42, 1.0, px);
                      final sy = glassLerp(0.32, 1.0, py);
                      // Closing fades content slightly ahead of the glass (`closeFade`).
                      final opacity = isClosing
                          ? glassSmoothstep(0.18, 0.85, animation.value)
                          : glassSmoothstep(0.0, 0.45, animation.value);

                      return Opacity(
                        opacity: opacity,
                        child: Transform(
                          alignment: origin,
                          transform: Matrix4.diagonal3Values(sx, sy, 1.0),
                          child: inner,
                        ),
                      );
                    },
                    child: child,
                  ),
          ),
        ),
      ],
    );
  }
}

/// Frosted Liquid Glass menu surface (`SURFACE` in `glass-menu.tsx`:
/// `rounded-3xl`, `p-1.5`, frosted translucent glass with hairline rim and
/// soft elevation shadow).
class GlassMenuSurface extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const GlassMenuSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(6),
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = dark
        ? const Color(0xFF14181F).withValues(alpha: 0.80)
        : Colors.white.withValues(alpha: 0.80);
    final border = dark
        ? Colors.white.withValues(alpha: 0.22)
        : Colors.black.withValues(alpha: 0.085);

    return Material(
      color: Colors.transparent,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.34 : 0.105),
              blurRadius: dark ? 52 : 44,
              offset: const Offset(0, 18),
            ),
            if (!dark)
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.045),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Container(
              padding: padding,
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: border, width: 0.8),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Quiet group heading (`GlassMenuLabel` in `glass-menu.tsx`:
/// `px-3.5 pt-2 pb-1 text-xs font-medium opacity-55`).
class GlassMenuLabel extends StatelessWidget {
  final String text;

  const GlassMenuLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Colors.white : const Color(0xFF171717);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: fg.withValues(alpha: 0.55),
          letterSpacing: 0.1,
        ),
      ),
    );
  }
}

/// Hairline separator (`GlassMenuSeparator` in `glass-menu.tsx`:
/// `mx-3.5 my-1 h-px bg-current/15`).
class GlassMenuSeparator extends StatelessWidget {
  const GlassMenuSeparator({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      height: 1,
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      color: (dark ? Colors.white : Colors.black).withValues(alpha: 0.11),
    );
  }
}

/// Standard interactive menu row (`ROW` in `glass-menu.tsx`:
/// `h-10`, `rounded-2xl`, `px-3.5`, `gap-2.5`, `text-[15px] font-medium`).
class GlassMenuItem extends StatefulWidget {
  final IconData? icon;
  final Widget? leading;
  final String label;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool destructive;
  final bool selected;

  const GlassMenuItem({
    super.key,
    this.icon,
    this.leading,
    required this.label,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.destructive = false,
    this.selected = false,
  });

  @override
  State<GlassMenuItem> createState() => _GlassMenuItemState();
}

class _GlassMenuItemState extends State<GlassMenuItem> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final enabled = widget.onTap != null;
    final baseFg = widget.destructive
        ? (dark ? const Color(0xFFF87171) : const Color(0xFFDC2626))
        : (dark ? Colors.white : const Color(0xFF171717));
    final fg = enabled ? baseFg : baseFg.withValues(alpha: 0.4);
    final highlight = (_hovered || _pressed) && enabled;

    return MouseRegion(
      cursor: enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.forbidden,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOut,
          constraints: BoxConstraints(
            minHeight: widget.subtitle == null ? 40 : 48,
          ),
          padding: EdgeInsets.symmetric(
            horizontal: 14,
            vertical: widget.subtitle == null ? 0 : 6,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: highlight
                ? (dark
                      ? Colors.white.withValues(alpha: 0.11)
                      : Colors.black.withValues(alpha: 0.08))
                : Colors.transparent,
          ),
          child: Row(
            children: [
              if (widget.leading != null) ...[
                widget.leading!,
                const SizedBox(width: 10),
              ] else if (widget.icon != null) ...[
                Icon(widget.icon, size: 18, color: fg.withValues(alpha: 0.85)),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: widget.selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: fg,
                        letterSpacing: -0.1,
                      ),
                    ),
                    if (widget.subtitle != null) ...[
                      const SizedBox(height: 1),
                      Text(
                        widget.subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: baseFg.withValues(alpha: 0.52),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (widget.trailing != null) ...[
                const SizedBox(width: 12),
                widget.trailing!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Radio choice row (`GlassMenuRadioItem` in `glass-menu.tsx`: trailing `size-2`
/// solid dot when selected).
class GlassMenuRadioItem extends StatelessWidget {
  final IconData? icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  const GlassMenuRadioItem({
    super.key,
    this.icon,
    required this.label,
    required this.selected,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Colors.white : const Color(0xFF171717);
    return GlassMenuItem(
      icon: icon,
      label: label,
      selected: selected,
      onTap: onTap,
      trailing: AnimatedScale(
        scale: selected ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        child: Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
        ),
      ),
    );
  }
}

/// Toggle switch row inside a `GlassMenu` using `GlassSwitch`.
class GlassMenuSwitchItem extends StatelessWidget {
  final IconData? icon;
  final Widget? leading;
  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const GlassMenuSwitchItem({
    super.key,
    this.icon,
    this.leading,
    required this.label,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return GlassMenuItem(
      icon: icon,
      leading: leading,
      label: label,
      subtitle: subtitle,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      trailing: Transform.scale(
        scale: 0.84,
        alignment: Alignment.centerRight,
        child: GlassSwitch(value: value, onChanged: onChanged),
      ),
    );
  }
}
