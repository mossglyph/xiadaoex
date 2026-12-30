import 'dart:collection';
import 'dart:typed_data';

import 'package:float_column/float_column.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:html_to_text/html_to_text.dart';
import 'package:xdnmb_api/xdnmb_api.dart' hide Image;

import '../data/services/settings.dart';
import '../utils/desktop_interaction.dart';
import '../utils/extensions.dart';
import '../utils/regex.dart';
import '../utils/text.dart';
import '../utils/url.dart';
import 'desktop_interactions.dart';
import 'expanded_reference.dart';
import 'image.dart';
import 'listenable.dart';

Map<String, OnTagCallback> onHiddenTag(OnTagCallback onHiddenText) =>
    HashMap.fromEntries([MapEntry('h', onHiddenText)]);

class TextContent extends StatefulWidget {
  final String text;

  final int? maxLines;

  final OnTapLinkCallback? onTapLink;

  final OnImageCallback? onImage;

  const TextContent(
      {super.key,
      required this.text,
      this.maxLines,
      this.onTapLink,
      this.onImage});

  @override
  State<TextContent> createState() => _TextContentState();
}

class _TextContentState extends State<TextContent> {
  late final HtmlText _htmlText;

  @override
  void initState() {
    super.initState();

    _htmlText = HtmlText(
      context,
      widget.text,
      onTapLink: widget.onTapLink,
      onText: (context, text) => Regex.onText(text),
      isParsingTextRecursively: true,
      onImage: widget.onImage,
    );
  }

  @override
  void dispose() {
    _htmlText.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RichText(
        text: _htmlText.toTextSpan(),
        maxLines: widget.maxLines,
        overflow: widget.maxLines.textOverflow,
      );
}

class Content extends StatefulWidget {
  final PostBase post;

  final int? mainPostId;

  final String? poUserHash;

  final int? maxLines;

  final OnTapLinkCallback? onTapLink;

  /// 涂鸦后调用，参数是图片数据
  final ValueSetter<Uint8List>? onPaintImage;

  final bool displayImage;

  final bool canReturnImageData;

  final bool canTapHiddenText;

  final bool allowShowLargeImageInPlace;

  final bool enableTextSelection;

  final bool enableLinkHoverPreview;

  final Color? hiddenTextColor;

  final TextStyle? textStyle;

  final OnTextCallback? onText;

  /// 是否把正文里的引用默认展开；带行数上限的列表卡片不展开
  final bool expandReferences;

  /// 本串在引用链中的层数，普通串为 0
  final int referenceDepth;

  /// 当前批次允许展开到的层数；不传时读「引用展开层数」设置，
  /// 递归展开时由上一层显式传入，不能被设置覆盖。
  final int? referenceLimit;

  /// 引用请求函数，仅供测试注入
  final ReferenceFetcher? referenceFetcher;

  /// 引用串号被单击时调用，参数是串号；不传则弹引用预览
  final ValueSetter<int>? onTapReferenceId;

  /// 引用串号被长按时调用，参数是串号；不传则复制串号引用
  final ValueSetter<int>? onCopyReference;

  /// 覆盖正文文字，供引用切段后的文字段复用本组件
  final String? contentOverride;

  const Content(
      {super.key,
      required this.post,
      this.mainPostId,
      this.poUserHash,
      this.maxLines,
      this.onTapLink,
      this.onPaintImage,
      this.displayImage = true,
      this.canReturnImageData = false,
      this.canTapHiddenText = false,
      this.allowShowLargeImageInPlace = true,
      this.enableTextSelection = false,
      this.enableLinkHoverPreview = true,
      this.hiddenTextColor,
      this.textStyle,
      this.onText,
      this.expandReferences = true,
      this.referenceDepth = 0,
      this.referenceLimit,
      this.referenceFetcher,
      this.onTapReferenceId,
      this.onCopyReference,
      this.contentOverride})
      : assert(onPaintImage == null || displayImage),
        assert(!canReturnImageData || (displayImage && onPaintImage != null)),
        assert(!canTapHiddenText || onTapLink != null);

  @override
  State<Content> createState() => _ContentState();
}

class _ContentState extends State<Content> {
  HtmlText? _htmlText;

  late final String? _text;

  final List<HiddenText> _hiddenTextList = [];

  final List<TapGestureRecognizer> _linkRecognizers = [];

  static const double _middleClickMoveThreshold = 8.0;

  int? _middlePointer;
  Offset? _middleDownPosition;
  String? _middleLink;
  String? _middleSpanText;
  BuildContext? _middleLinkContext;

  bool get _hasHiddenText => _text != null;

  String get _content => widget.contentOverride ?? widget.post.content;

  /// 切段结果；为空表示不展开引用，走原渲染路径
  List<ContentSegment>? get _segments {
    if (!widget.expandReferences || widget.maxLines != null) return null;
    final segments = Regex.splitReferences(_content);
    return segments.any((segment) => segment.isReference) ? segments : null;
  }

  void _clearMiddleClickState() {
    _middlePointer = null;
    _middleDownPosition = null;
    _middleLink = null;
    _middleSpanText = null;
    _middleLinkContext = null;
  }

  void _onMiddlePointerDownLink(
    PointerDownEvent event,
    BuildContext ctx,
    String link,
    String spanText,
  ) {
    _middlePointer = event.pointer;
    _middleDownPosition = event.position;
    _middleLink = link;
    _middleSpanText = spanText;
    _middleLinkContext = ctx;
    MiddleClickCoordinator.beginLinkTargetPress();
  }

  void _onRichTextPointerUp(PointerUpEvent event) {
    if (event.kind != PointerDeviceKind.mouse ||
        _middlePointer == null ||
        event.pointer != _middlePointer) {
      return;
    }
    final downPos = _middleDownPosition;
    final link = _middleLink;
    final spanText = _middleSpanText;
    final linkCtx = _middleLinkContext;
    _clearMiddleClickState();
    if (downPos == null || link == null || spanText == null || linkCtx == null) {
      MiddleClickCoordinator.reset();
      return;
    }
    final moved = (event.position - downPos).distance;
    if (moved < _middleClickMoveThreshold &&
        MiddleClickCoordinator.completeLinkTargetPress()) {
      if (!linkCtx.mounted) return;
      _handleLinkTap(linkCtx, link, spanText, true);
    } else if (moved >= _middleClickMoveThreshold) {
      MiddleClickCoordinator.reset();
    }
  }

  void _onRichTextPointerCancel(PointerCancelEvent event) {
    if (_middlePointer != null && event.pointer == _middlePointer) {
      _clearMiddleClickState();
      MiddleClickCoordinator.reset();
    }
  }

  void _refresh() {
    if (mounted) {
      setState(() {});
    }
  }

  void _disposeLinkRecognizers() {
    for (final r in _linkRecognizers) {
      r.dispose();
    }
    _linkRecognizers.clear();
  }

  String? _onText(BuildContext context, String text) {
    final text_ = widget.onText?.call(context, text);

    return Regex.onText(text_ ?? text) ?? text_;
  }

  void _handleLinkTap(
    BuildContext ctx,
    String link,
    String spanText,
    bool openInBackgroundTab,
  ) {
    HoverReferencePreviewController.instance.dismiss();
    HoverLinkTooltipController.instance.dismiss();

    if (openInBackgroundTab) {
      parseUrl(
        url: link,
        mainPostId: widget.mainPostId,
        poUserHash: widget.poUserHash,
        openInBackgroundTab: true,
      );
      return;
    }
    widget.onTapLink?.call(ctx, link, spanText);
  }

  InlineSpan _buildTextSpan(
    BuildContext ctx,
    String spanText,
    TextStyle spanStyle,
    String? link,
  ) {
    if (link == null) {
      return TextSpan(text: spanText, style: spanStyle);
    }

    LinkTapGestureRecognizer? recognizer;
    if (widget.onTapLink != null) {
      recognizer = LinkTapGestureRecognizer()
        ..onTap = () {
          _handleLinkTap(
            ctx,
            link,
            spanText,
            DesktopInteractionHub.isCtrlOrMetaPressed(),
          );
        }
        ..onMiddlePointerDown = (event) {
          _onMiddlePointerDownLink(
            event,
            ctx,
            link,
            spanText,
          );
        };
      _linkRecognizers.add(recognizer);
    }

    final int? refPostId = tryParseReferencePostId(link);
    return TextSpan(
      text: spanText,
      style: spanStyle,
      recognizer: recognizer,
      mouseCursor:
          widget.onTapLink != null ? SystemMouseCursors.click : null,
      onEnter: (event) {
        if (event.kind != PointerDeviceKind.mouse) return;
        if (!widget.enableLinkHoverPreview ||
            !SettingsService.isDesktopHoverEnabledSafe) {
          return;
        }
        if (refPostId != null) {
          HoverReferencePreviewController.instance.scheduleShow(
            context: ctx,
            postId: refPostId,
            globalPosition: event.position,
            mainPostId: widget.mainPostId,
            poUserHash: widget.poUserHash,
          );
        } else {
          HoverLinkTooltipController.instance.scheduleShow(
            context: ctx,
            url: link,
            globalPosition: event.position,
          );
        }
      },
      onExit: (event) {
        if (event.kind != PointerDeviceKind.mouse) return;
        if (refPostId != null) {
          HoverReferencePreviewController.instance.scheduleClose();
        } else {
          HoverLinkTooltipController.instance.dismiss();
        }
      },
    );
  }

  void _setHtmlText() {
    if (!_hasHiddenText) {
      _disposeLinkRecognizers();
      _htmlText = HtmlText(
        context,
        _content,
        onTapLink: widget.onTapLink,
        onText: _onText,
        isParsingTextRecursively: true,
        buildText: widget.onTapLink != null ? _buildTextSpan : null,
        textStyle: widget.textStyle,
      );
    }
  }

  void _setHiddenText() {
    if (_hasHiddenText) {
      int index = 0;
      _disposeLinkRecognizers();
      _htmlText?.dispose();

      _htmlText = HtmlText(
        context,
        _text!,
        onTapLink: widget.onTapLink,
        onText: _onText,
        isParsingTextRecursively: true,
        buildText: widget.onTapLink != null ? _buildTextSpan : null,
        onTags: onHiddenTag(
          (context, element, textStyle) {
            if (widget.canTapHiddenText) {
              late final HiddenText text;
              if (index == _hiddenTextList.length) {
                text = HiddenText();
                _hiddenTextList.add(text);
              } else if (index < _hiddenTextList.length) {
                text = _hiddenTextList[index];
              } else {
                debugPrint('无效的_hiddenTextList index：$index');
                return null;
              }
              index++;

              return getHiddenText(
                context: context,
                element: element,
                textStyle: textStyle,
                hiddenColor: widget.hiddenTextColor,
                getHiddenText: () => text,
                refresh: _refresh,
                onTapLink: widget.onTapLink,
                onTapLinkWithModifier: _handleLinkTap,
                onMiddlePointerDownLink: _onMiddlePointerDownLink,
                mainPostId: widget.mainPostId,
                poUserHash: widget.poUserHash,
                enableLinkHoverPreview: widget.enableLinkHoverPreview,
              );
            } else {
              return getHiddenText(
                context: context,
                element: element,
                textStyle: textStyle,
                hiddenColor: widget.hiddenTextColor,
              );
            }
          },
        ),
        textStyle: widget.textStyle,
      );
    }
  }

  @override
  void initState() {
    super.initState();

    _text = Regex.replaceHiddenTag(_content);

    _setHtmlText();
  }

  @override
  void didUpdateWidget(covariant Content oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (!_hasHiddenText &&
        (widget.textStyle != oldWidget.textStyle ||
            _content != (oldWidget.contentOverride ?? oldWidget.post.content) ||
            widget.mainPostId != oldWidget.mainPostId ||
            widget.poUserHash != oldWidget.poUserHash)) {
      assert(_hiddenTextList.isEmpty);

      _htmlText?.dispose();
      _setHtmlText();
    }
  }

  @override
  void dispose() {
    if (_middlePointer != null) {
      _clearMiddleClickState();
      MiddleClickCoordinator.reset();
    }
    _disposeLinkRecognizers();
    for (final text in _hiddenTextList) {
      text.dispose();
    }
    _htmlText?.dispose();

    super.dispose();
  }

  /// 引用展开渲染：文字段复用本组件，引用段交给 [ExpandedReference]，
  /// 图片只在第一个文字段（或引用段之前）出现一次。
  Widget _buildExpanded(BuildContext context, List<ContentSegment> segments) {
    final settings = SettingsService.to;
    final children = <Widget>[];
    bool imagePlaced = false;

    Widget thumbImage() => ThumbImage(
          post: widget.post,
          poUserHash: widget.poUserHash,
          onPaintImage: widget.onPaintImage,
          canReturnImageData: widget.canReturnImageData,
          allowShowLargeImageInPlace: widget.allowShowLargeImageInPlace,
        );

    for (final segment in segments) {
      if (segment.isReference) {
        if (!imagePlaced &&
            settings.showImage &&
            widget.displayImage &&
            widget.post.hasImage) {
          children.add(Align(
            alignment: Alignment.centerLeft,
            child: thumbImage(),
          ));
          imagePlaced = true;
        }
        children.add(ExpandedReference(
          postId: segment.referenceId!,
          depth: widget.referenceDepth + 1,
          limit: widget.referenceLimit ?? settings.referenceExpandDepth,
          mainPostId: widget.mainPostId,
          poUserHash: widget.poUserHash,
          onTapLink: widget.onTapLink,
          canTapHiddenText: widget.canTapHiddenText,
          enableTextSelection: widget.enableTextSelection,
          hiddenTextColor: widget.hiddenTextColor,
          textStyle: widget.textStyle,
          onText: widget.onText,
          fetcher: widget.referenceFetcher,
          onTapReferenceId: widget.onTapReferenceId,
          onCopyReference: widget.onCopyReference,
        ));
      } else {
        children.add(Content(
          post: widget.post,
          mainPostId: widget.mainPostId,
          poUserHash: widget.poUserHash,
          onTapLink: widget.onTapLink,
          onPaintImage: imagePlaced ? null : widget.onPaintImage,
          displayImage: !imagePlaced && widget.displayImage,
          canReturnImageData: !imagePlaced && widget.canReturnImageData,
          canTapHiddenText: widget.canTapHiddenText,
          allowShowLargeImageInPlace: widget.allowShowLargeImageInPlace,
          enableTextSelection: widget.enableTextSelection,
          enableLinkHoverPreview: widget.enableLinkHoverPreview,
          hiddenTextColor: widget.hiddenTextColor,
          textStyle: widget.textStyle,
          onText: widget.onText,
          expandReferences: false,
          contentOverride: segment.text,
        ));
        imagePlaced = true;
      }
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    final segments = _segments;
    if (segments != null) {
      return ListenBuilder(
        listenable: Listenable.merge([
          settings.showImageListenable,
          settings.referenceExpandDepthListenable,
        ]),
        builder: (context, child) => _buildExpanded(context, segments),
      );
    }

    _setHiddenText();

    Widget buildRichText(BuildContext textContext) {
      final Widget richText = RichText(
        text: _htmlText!.toTextSpan(),
        maxLines: widget.maxLines,
        overflow: widget.maxLines.textOverflow,
        strutStyle: widget.textStyle.sameHeightStrutStyle,
        selectionRegistrar: widget.enableTextSelection
            ? SelectionContainer.maybeOf(textContext)
            : null,
        selectionColor: widget.enableTextSelection
            ? Theme.of(textContext).textSelectionTheme.selectionColor
            : null,
      );
      if (widget.onTapLink == null) return richText;
      return Listener(
        behavior: HitTestBehavior.translucent,
        onPointerUp: _onRichTextPointerUp,
        onPointerCancel: _onRichTextPointerCancel,
        child: richText,
      );
    }

    final Widget text = widget.enableTextSelection
        ? SelectionArea(child: Builder(builder: buildRichText))
        : buildRichText(context);

    return ListenBuilder(
      listenable: settings.showImageListenable,
      builder: (context, child) =>
          (settings.showImage && widget.displayImage && widget.post.hasImage)
              ? FloatColumn(
                  children: [
                    Floatable(
                      float: FCFloat.start,
                      padding: const EdgeInsets.only(right: 5.0),
                      child: ThumbImage(
                        post: widget.post,
                        poUserHash: widget.poUserHash,
                        onPaintImage: widget.onPaintImage,
                        canReturnImageData: widget.canReturnImageData,
                        allowShowLargeImageInPlace:
                            widget.allowShowLargeImageInPlace,
                      ),
                    ),
                    text,
                  ],
                )
              : text,
    );
  }
}
