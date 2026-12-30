import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:html_to_text/html_to_text.dart';

import '../data/services/blacklist.dart';
import '../data/services/settings.dart';
import '../data/services/xdnmb_client.dart';
import '../routes/routes.dart';
import '../utils/desktop_interaction.dart';
import '../utils/exception.dart';
import '../utils/extensions.dart';
import '../utils/theme.dart';
import '../utils/toast.dart';
import '../utils/url.dart';
import 'content.dart';
import 'listenable.dart';
import 'post.dart';
import 'reference.dart';

/// 引用展开的总层数上限，与「引用展开层数」设置无关，固定 15 层。
const int referenceExpandMaxDepth = 15;

/// 引用请求函数，仅供测试注入
typedef ReferenceFetcher = Future<ReferenceWithData> Function(int postId);

/// 正文里一条引用的展开形态：左侧竖线加被引用串的标题行与正文，
/// 正文里的引用继续递归。超过当前批次上限时先留一条可点的引用行，
/// 点一次再展开一批；到总上限后只剩普通引用行。
class ExpandedReference extends StatefulWidget {
  final int postId;

  /// 本层层数，从 1 开始
  final int depth;

  /// 当前批次允许展开到的层数
  final int limit;

  final int? mainPostId;

  final String? poUserHash;

  final OnTapLinkCallback? onTapLink;

  final bool canTapHiddenText;

  final bool enableTextSelection;

  final Color? hiddenTextColor;

  final TextStyle? textStyle;

  final OnTextCallback? onText;

  final ReferenceFetcher? fetcher;

  /// 串号被单击时调用，参数是串号；不传则弹引用预览
  final ValueSetter<int>? onTapReferenceId;

  /// 串号被长按时调用，参数是串号；不传则复制串号引用
  final ValueSetter<int>? onCopyReference;

  const ExpandedReference({
    super.key,
    required this.postId,
    required this.depth,
    required this.limit,
    this.mainPostId,
    this.poUserHash,
    this.onTapLink,
    this.canTapHiddenText = false,
    this.enableTextSelection = false,
    this.hiddenTextColor,
    this.textStyle,
    this.onText,
    this.fetcher,
    this.onTapReferenceId,
    this.onCopyReference,
  });

  @override
  State<ExpandedReference> createState() => _ExpandedReferenceState();
}

class _ExpandedReferenceState extends State<ExpandedReference> {
  bool _manuallyExpanded = false;

  bool _collapsed = false;

  bool _loading = false;

  bool _notExist = false;

  bool _failed = false;

  ReferenceWithData? _data;

  ReferenceRequest? _request;

  int _loadGeneration = 0;

  int get _effectiveLimit => _manuallyExpanded
      ? min(
          widget.depth + SettingsService.to.referenceExpandDepth - 1,
          referenceExpandMaxDepth,
        )
      : widget.limit;

  bool get _shouldExpand => widget.depth <= _effectiveLimit;

  @override
  void initState() {
    super.initState();
    ReferenceCache.revisionListenable.addListener(_onCacheRevision);
    if (_shouldExpand) {
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant ExpandedReference oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.postId != oldWidget.postId) {
      // 列表复用组件位置换了串号：旧请求释放等待，状态全部重来，
      // 不能把上一条引用的内容套到新串号上。
      _request?.cancel();
      _request = null;
      _loadGeneration++;
      _manuallyExpanded = false;
      _collapsed = false;
      _data = null;
      _loading = false;
      _notExist = false;
      _failed = false;
      if (_shouldExpand) {
        _load();
      }
    } else if (_data == null &&
        !_loading &&
        !_failed &&
        !_notExist &&
        _shouldExpand) {
      _load();
    }
  }

  @override
  void dispose() {
    ReferenceCache.revisionListenable.removeListener(_onCacheRevision);
    // 划出屏幕的引用释放等待：排队中没发出的请求就此撤掉，
    // 同串号还有别处在等时不受影响。
    _request?.cancel();
    _loadGeneration++;
    super.dispose();
  }

  /// 本处加载失败后，同串号在别处加载成功进了缓存，直接复用，
  /// 不用把每一处重复引用都点一遍重试。
  void _onCacheRevision() {
    if (!mounted || _data != null || _loading || !_failed) return;
    final cached = ReferenceCache.peek(widget.postId);
    if (cached == null) return;
    setState(() {
      _data = cached;
      _failed = false;
    });
  }

  void _load({bool forceRefresh = false}) {
    final generation = ++_loadGeneration;
    if (!forceRefresh) {
      final cached = ReferenceCache.peek(widget.postId);
      if (cached != null) {
        _request?.cancel();
        _request = null;
        _data = cached;
        _loading = false;
        _notExist = false;
        _failed = false;
        return;
      }
    }
    _loading = true;
    _notExist = false;
    _failed = false;
    // 自动展开走普通队列限流延时加载；手动点重试是用户主动操作，优先。
    final request = ReferenceCache.acquire(
      widget.postId,
      forceRefresh: forceRefresh,
      fetcher: widget.fetcher,
      priority: forceRefresh
          ? ReferenceLoadPriority.high
          : ReferenceLoadPriority.normal,
    );
    _request?.cancel();
    _request = request;
    request.future
        .then((data) {
          if (!mounted || generation != _loadGeneration) return;
          setState(() {
            _data = data;
            _loading = false;
          });
        })
        .catchError((Object e) {
          if (!mounted ||
              generation != _loadGeneration ||
              e is ReferenceLoadCancelled) {
            return;
          }
          setState(() {
            _loading = false;
            if (exceptionMessage(e).contains('该串不存在')) {
              _notExist = true;
            } else {
              _failed = true;
            }
          });
        });
  }

  void _expandNextBatch() {
    setState(() {
      _manuallyExpanded = true;
    });
    _load();
  }

  void _tapPostId(int postId) {
    if (widget.onTapReferenceId != null) {
      widget.onTapReferenceId!(postId);
      return;
    }
    parseUrl(
      url: AppRoutes.referenceUrl(postId),
      mainPostId: widget.mainPostId,
      poUserHash: widget.poUserHash,
      openInBackgroundTab: DesktopInteractionHub.isCtrlOrMetaPressed(),
    );
  }

  Future<void> _copyPostId(int postId) async {
    if (widget.onCopyReference != null) {
      widget.onCopyReference!(postId);
      return;
    }
    await Clipboard.setData(ClipboardData(text: postId.toPostReference()));
    showToast('已复制 ${postId.toPostReference()}');
  }

  TextStyle get _referenceStyle =>
      (widget.textStyle ?? AppTheme.postContentTextStyle).merge(
        const TextStyle(color: Color(0xff789922)),
      );

  /// 未展开的引用行：点串号展开下一批，或到上限后的普通引用行
  Widget _buildReferenceLine({required bool expandable}) {
    final line = Text(widget.postId.toPostReference(), style: _referenceStyle);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.0),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: expandable
              ? _expandNextBatch
              : () => _tapPostId(widget.postId),
          onLongPress: () => _copyPostId(widget.postId),
          child: line,
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final chevron = IconButton(
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28.0, minHeight: 28.0),
      tooltip: _collapsed ? '展开' : '折叠',
      icon: AnimatedRotation(
        turns: _collapsed ? -0.25 : 0.0,
        duration: const Duration(milliseconds: 150),
        child: const Icon(
          Icons.expand_more,
          size: 18.0,
          color: AppTheme.iconColor,
        ),
      ),
      onPressed: () {
        setState(() {
          _collapsed = !_collapsed;
        });
      },
    );

    final data = _data;
    if (data == null) {
      return Row(
        children: [
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => _tapPostId(widget.postId),
              onLongPress: () => _copyPostId(widget.postId),
              child: Text(
                widget.postId.toPostReference(),
                style: _referenceStyle,
              ),
            ),
          ),
          const Spacer(),
          chevron,
        ],
      );
    }

    return PostHeaderRow(
      post: data.reference,
      poUserHash: widget.poUserHash,
      onTapPostId: _tapPostId,
      onLongPressPostId: _copyPostId,
      trailing: chevron,
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return Text(
        '加载中…',
        style: (widget.textStyle ?? AppTheme.postContentTextStyle).merge(
          const TextStyle(color: AppTheme.headerColor),
        ),
      );
    }
    if (_notExist) {
      return Text(
        '引用不存在',
        style: (widget.textStyle ?? AppTheme.postContentTextStyle).merge(
          const TextStyle(color: AppTheme.headerColor),
        ),
      );
    }
    if (_failed) {
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () {
            setState(() {
              _load(forceRefresh: true);
            });
          },
          child: Text('加载失败，点击重试', style: AppTheme.boldRed),
        ),
      );
    }

    final reference = _data!.reference;
    return ListenBuilder(
      listenable: BlacklistService.to.postAndUserBlacklistNotifier,
      builder: (context, child) {
        if (reference.isBlocked()) {
          return Text(
            '本串已被屏蔽',
            style: (widget.textStyle ?? AppTheme.postContentTextStyle).merge(
              const TextStyle(color: AppTheme.headerColor),
            ),
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (reference.title.isNotEmpty && reference.title != '无标题')
              PostTitle(title: reference.title, textStyle: widget.textStyle),
            if (reference.name.isNotEmpty && reference.name != '无名氏')
              PostName(name: reference.name, textStyle: widget.textStyle),
            Content(
              post: reference,
              mainPostId: widget.mainPostId,
              poUserHash: widget.poUserHash,
              onTapLink: widget.onTapLink,
              canTapHiddenText: widget.canTapHiddenText,
              enableTextSelection: widget.enableTextSelection,
              hiddenTextColor: widget.hiddenTextColor,
              textStyle: widget.textStyle,
              onText: widget.onText,
              referenceDepth: widget.depth,
              referenceLimit: _effectiveLimit,
              referenceFetcher: widget.fetcher,
              onTapReferenceId: widget.onTapReferenceId,
              onCopyReference: widget.onCopyReference,
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_shouldExpand) {
      return _ReferenceRail(
        dashed: false,
        child: _buildReferenceLine(
          expandable: _effectiveLimit < referenceExpandMaxDepth,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: _ReferenceRail(
        dashed: _notExist,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(),
            // 折叠时保留子树，已展开层数和已拉回的内容不丢
            Offstage(offstage: _collapsed, child: _buildBody()),
          ],
        ),
      ),
    );
  }
}

/// 左侧竖线，右侧不设边框，正文占满宽度
class _ReferenceRail extends StatelessWidget {
  final bool dashed;

  final Widget child;

  const _ReferenceRail({required this.dashed, required this.child});

  @override
  Widget build(BuildContext context) {
    // 不能用 IntrinsicHeight 量高度：正文里的浮动图片（FloatColumn）
    // 不支持固有尺寸计算，量出来的高度不含图片，图片会溢出压住后续内容。
    // 改用 Stack 让竖线跟随子组件的实际高度拉伸。
    return Stack(
      children: [
        Positioned(
          left: 0.0,
          top: 0.0,
          bottom: 0.0,
          width: 2.0,
          child: CustomPaint(
            painter: _RailPainter(
              color: AppTheme.headerColor.withValues(alpha: 0.45),
              dashed: dashed,
            ),
          ),
        ),
        Padding(padding: const EdgeInsets.only(left: 12.0), child: child),
      ],
    );
  }
}

class _RailPainter extends CustomPainter {
  final Color color;

  final bool dashed;

  const _RailPainter({required this.color, required this.dashed});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = size.width;
    final x = size.width / 2;
    if (!dashed) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      return;
    }
    const dashHeight = 4.0;
    const gapHeight = 3.0;
    double y = 0;
    while (y < size.height) {
      canvas.drawLine(
        Offset(x, y),
        Offset(x, min(y + dashHeight, size.height)),
        paint,
      );
      y += dashHeight + gapHeight;
    }
  }

  @override
  bool shouldRepaint(_RailPainter oldDelegate) =>
      color != oldDelegate.color || dashed != oldDelegate.dashed;
}
