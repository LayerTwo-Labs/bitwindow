import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

enum ButtonVariant {
  primary,
  secondary,
  destructive,
  outline,
  ghost,
  link,
  icon,
}

class SailButton extends StatefulWidget {
  final String? label;
  final Future<void> Function()? onPressed;
  final ButtonVariant variant;
  final bool loading;
  final String? loadingLabel;
  final bool disabled;
  final SailSVGAsset? icon;
  final SailSVGAsset? endIcon;
  // Icon rendered after the label, tinted with the variant's foreground color.
  final SailSVGAsset? trailingIcon;
  final EdgeInsets? padding;
  final double? iconHeight;
  final double? iconWidth;
  final bool small;
  final bool insideTable;
  final Color? textColor;
  final bool skipLoading;

  /// Shows the label in regular weight.
  final bool plainLabel;

  const SailButton({
    super.key,
    this.label,
    required this.onPressed,
    this.variant = ButtonVariant.primary,
    this.loading = false,
    this.loadingLabel,
    this.disabled = false,
    this.icon,
    this.endIcon,
    this.trailingIcon,
    this.iconHeight,
    this.iconWidth,
    this.padding,
    this.small = false,
    this.insideTable = false,
    this.textColor,
    this.skipLoading = false,
    this.plainLabel = false,
  }) : assert(
         variant != ButtonVariant.icon || (icon != null && label == null),
         'Icon must be set with no label for icon-variant',
       ),
       assert(
         (variant == ButtonVariant.icon || variant == ButtonVariant.destructive) || (label != null),
         'Label must be set',
       );

  @override
  State<SailButton> createState() => _SailButtonState();
}

class _SailButtonState extends State<SailButton> {
  bool _internalLoading = false;

  bool get _isLoading => (widget.loading || _internalLoading) && !widget.skipLoading;

  Future<void> _handlePress() async {
    if (widget.onPressed == null || _isLoading) {
      return;
    }

    try {
      setState(() => _internalLoading = true);
      await widget.onPressed!();
      if (mounted) {
        setState(() => _internalLoading = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _internalLoading = false);
      }
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final colors = theme.colors;
    final style = _getVariantStyle(
      widget.variant,
      colors,
      widget.textColor,
      theme.chrome.borderedButtons,
    );
    final dense = theme.chrome.density.buttonPadding;
    final content = _ButtonContent(
      foregroundColor: style.foregroundColor,
      variant: widget.variant,
      isLoading: _isLoading,
      loadingLabel: widget.loadingLabel,
      icon: widget.icon,
      endIcon: widget.endIcon,
      trailingIcon: widget.trailingIcon,
      iconHeight: widget.iconHeight,
      iconWidth: widget.iconWidth,
      label: widget.label,
      small: widget.small,
      insideTable: widget.insideTable,
      plainLabel: widget.plainLabel,
    );

    return _SailScaleButton(
      onPressed: _handlePress,
      disabled: widget.disabled || widget.onPressed == null,
      loading: _isLoading,
      variant: widget.variant,
      color: style.backgroundColor,
      borderColor: style.borderColor,
      hoverColor: style.hoverColor,
      child: Padding(
        padding:
            widget.padding ??
            (widget.insideTable
                ? EdgeInsets.only(top: 4, bottom: 4, left: 6, right: 6)
                : (widget.variant == ButtonVariant.icon
                      ? dense != null
                            ? EdgeInsets.all(dense.top - 1)
                            : widget.small
                            ? EdgeInsets.all(8)
                            : EdgeInsets.all(12)
                      : dense ??
                            const EdgeInsets.only(
                              top: 8,
                              bottom: 8,
                              left: 12,
                              right: 12,
                            ))),
        child: content,
      ),
    );
  }
}

class _ButtonContent extends StatelessWidget {
  final Color foregroundColor;
  final ButtonVariant variant;
  final bool isLoading;
  final String? loadingLabel;
  final SailSVGAsset? icon;
  final SailSVGAsset? endIcon;
  final SailSVGAsset? trailingIcon;
  final double? iconHeight;
  final double? iconWidth;
  final String? label;
  final bool small;
  final bool insideTable;
  final bool plainLabel;

  const _ButtonContent({
    required this.foregroundColor,
    required this.variant,
    required this.isLoading,
    this.loadingLabel,
    this.icon,
    this.endIcon,
    this.trailingIcon,
    this.iconHeight,
    this.iconWidth,
    this.label,
    required this.small,
    required this.insideTable,
    required this.plainLabel,
  });

  TextDecoration? get _labelDecoration => variant == ButtonVariant.link ? TextDecoration.underline : null;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (isLoading) ...[
          SizedBox(
            width: label != null ? 12 : 14,
            height: label != null ? 12 : 14,
            child: LoadingIndicator.insideButton(foregroundColor),
          ),
          if (label != null) const SizedBox(width: 8),
        ] else if (icon != null || endIcon != null) ...[
          if (icon != null)
            SailSVG.fromAsset(
              icon!,
              color: foregroundColor,
              height: iconHeight,
              width: (iconWidth ?? iconHeight) == null ? 14 : iconWidth,
            ),
          if (icon != null && label != null) const SizedBox(width: 8),
          if (endIcon != null)
            SailSVG.fromAsset(
              endIcon!,
              color: foregroundColor,
              height: iconHeight,
              width: (iconWidth ?? iconHeight) == null ? 14 : iconWidth,
            ),
          if (endIcon != null && label != null) const SizedBox(width: 8),
        ],
        if (label != null)
          small || insideTable
              ? SailText.primary10(
                  isLoading ? loadingLabel ?? 'Please wait' : label!,
                  color: foregroundColor,
                  bold: !plainLabel,
                  decoration: _labelDecoration,
                )
              : SailText.primary12(
                  isLoading ? loadingLabel ?? 'Please wait' : label!,
                  color: foregroundColor,
                  bold: !plainLabel,
                  decoration: _labelDecoration,
                ),
        if (trailingIcon != null) ...[
          if (label != null || icon != null || endIcon != null) const SizedBox(width: 6),
          SailSVG.fromAsset(
            trailingIcon!,
            color: foregroundColor,
            width: 10,
          ),
        ],
      ],
    );
  }
}

class _ButtonVariantStyle {
  final Color backgroundColor;
  final Color foregroundColor;
  final Color? borderColor;
  final Color? hoverColor;

  const _ButtonVariantStyle({
    required this.backgroundColor,
    required this.foregroundColor,
    this.borderColor,
    this.hoverColor,
  });
}

_ButtonVariantStyle _getVariantStyle(
  ButtonVariant variant,
  SailColor colors,
  Color? textColor,
  bool bordered,
) {
  final border = bordered ? colors.outlineButtonBorder : null;
  switch (variant) {
    case ButtonVariant.primary:
      return _ButtonVariantStyle(
        backgroundColor: colors.primaryButtonBackground,
        foregroundColor: textColor ?? colors.primaryButtonText,
        borderColor: bordered ? colors.primary : null,
        hoverColor: colors.primaryButtonHover,
      );
    case ButtonVariant.secondary:
      return _ButtonVariantStyle(
        backgroundColor: colors.secondaryButtonBackground,
        foregroundColor: textColor ?? colors.secondaryButtonText,
        borderColor: border,
        hoverColor: colors.secondaryButtonHover,
      );
    case ButtonVariant.destructive:
      return _ButtonVariantStyle(
        backgroundColor: colors.destructiveButtonBackground,
        foregroundColor: textColor ?? colors.destructiveButtonText,
        borderColor: border,
        hoverColor: colors.destructiveButtonHover,
      );
    case ButtonVariant.outline:
      return _ButtonVariantStyle(
        backgroundColor: Colors.transparent,
        foregroundColor: textColor ?? colors.outlineButtonText,
        borderColor: colors.outlineButtonBorder,
        hoverColor: colors.outlineButtonHover,
      );
    case ButtonVariant.ghost:
      return _ButtonVariantStyle(
        backgroundColor: Colors.transparent,
        foregroundColor: textColor ?? colors.textSecondary,
        hoverColor: colors.ghostButtonHover,
      );
    case ButtonVariant.link:
      return _ButtonVariantStyle(
        backgroundColor: Colors.transparent,
        foregroundColor: textColor ?? colors.linkButtonText,
        hoverColor: colors.linkButtonText,
      );
    case ButtonVariant.icon:
      return _ButtonVariantStyle(
        backgroundColor: Colors.transparent,
        foregroundColor: textColor ?? colors.ghostButtonText,
        hoverColor: colors.ghostButtonHover,
      );
  }
}

/// Copies [text] to the clipboard and clears it after [clearAfter], unless the clipboard holds other text by then.
Future<void> copySecretToClipboard(String text, {Duration clearAfter = const Duration(seconds: 60)}) async {
  await Clipboard.setData(ClipboardData(text: text));
  Timer(clearAfter, () async {
    try {
      final current = await Clipboard.getData(Clipboard.kTextPlain);
      if (current?.text == text) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    } catch (e) {
      GetIt.I.get<Logger>().e('could not clear secret from clipboard: $e');
    }
  });
}

class CopyButton extends StatefulWidget {
  final String text;
  final bool secret;

  /// Null keeps the standard padding.
  final EdgeInsets? padding;

  const CopyButton({super.key, required this.text, this.secret = false, this.padding});

  @override
  State<CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<CopyButton> {
  bool _copied = false;
  Timer? _resetTimer;

  @override
  void didUpdateWidget(CopyButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text && _copied) {
      setState(() => _copied = false);
      _resetTimer?.cancel();
    }
  }

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  void _resetCopiedState() {
    setState(() {
      _copied = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return SailButton(
      variant: ButtonVariant.icon,
      icon: _copied ? SailSVGAsset.iconCheck : SailSVGAsset.iconCopy,
      textColor: _copied ? SailColorScheme.green : null,
      padding: widget.padding ?? EdgeInsets.all(9.5),
      onPressed: () async {
        await (widget.secret ? copySecretToClipboard(widget.text) : Clipboard.setData(ClipboardData(text: widget.text)))
            .then((_) {
              if (mounted) {
                setState(() {
                  _copied = true;
                });
                // Reset after 2 seconds
                _resetTimer?.cancel();
                _resetTimer = Timer(
                  const Duration(seconds: 2),
                  _resetCopiedState,
                );
              }
            })
            .catchError((error) {
              if (context.mounted) {
                showSnackBar(context, 'Could not copy ${widget.text}: $error');
              }
            });
      },
    );
  }
}

class PasteButton extends StatelessWidget {
  final void Function(String text) onPaste;

  const PasteButton({super.key, required this.onPaste});

  @override
  Widget build(BuildContext context) {
    return SailButton(
      variant: ButtonVariant.icon,
      icon: SailSVGAsset.clipboardPaste,
      padding: EdgeInsets.all(10.5),
      onPressed: () async {
        try {
          final clipboardData = await Clipboard.getData(Clipboard.kTextPlain);
          if (clipboardData?.text != null) {
            onPaste(clipboardData!.text!);
          }
        } catch (e) {
          if (!context.mounted) {
            return;
          }
          showSnackBar(context, 'Error accessing clipboard');
        }
      },
    );
  }
}

class _SailScaleButton extends StatefulWidget {
  final Future<void> Function()? onPressed;
  final bool disabled;
  final bool loading;
  final ButtonVariant variant;
  final Color color;
  final Color? borderColor;
  final Color? hoverColor;
  final Widget child;

  const _SailScaleButton({
    required this.onPressed,
    required this.disabled,
    required this.loading,
    required this.variant,
    required this.color,
    required this.child,
    this.hoverColor,
    this.borderColor,
  });

  @override
  State<_SailScaleButton> createState() => __SailScaleButtonState();
}

class __SailScaleButtonState extends State<_SailScaleButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final isLink = widget.variant == ButtonVariant.link;
    final currentColor = _isHovered && widget.hoverColor != null ? widget.hoverColor! : widget.color;

    return Opacity(
      opacity: widget.disabled ? 0.5 : 1.0,
      child: SelectionContainer.disabled(
        child: MouseRegion(
          cursor: (widget.disabled || widget.loading) ? SystemMouseCursors.forbidden : SystemMouseCursors.click,
          onEnter: (_) => setState(() => _isHovered = widget.disabled ? _isHovered : true),
          onExit: (_) => setState(() => _isHovered = widget.disabled ? _isHovered : false),
          child: GestureDetector(
            onTap: widget.disabled ? null : widget.onPressed,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: isLink ? Colors.transparent : currentColor,
                borderRadius: isLink ? null : theme.chrome.buttonRadius ?? theme.chrome.radius,
                border: widget.borderColor != null ? Border.all(color: widget.borderColor!, width: 1) : null,
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}
