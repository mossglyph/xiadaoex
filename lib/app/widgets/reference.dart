import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../data/models/controller.dart';
import '../data/services/blacklist.dart';
import '../data/services/xdnmb_client.dart';
import '../routes/routes.dart';
import '../utils/desktop_interaction.dart';
import '../utils/exception.dart';
import '../utils/extensions.dart';
import '../utils/navigation.dart';
import '../utils/responsive.dart';
import '../utils/text.dart';
import '../utils/theme.dart';
import '../utils/toast.dart';
import '../utils/url.dart';
import 'anchored_popover.dart';
import 'dialog.dart';
import 'edit_post.dart';
import 'listenable.dart';
import 'post.dart';
import 'thread.dart';

/// 引用串加载优先级：正文里自动展开的引用走普通队列，
/// 用户主动打开的预览、后台打开和手动重试优先。
enum ReferenceLoadPriority { normal, high }

/// 本处等待被取消（等待它的组件已离开）。同一串号还有其他
/// 等待者时请求照常，已经发出的请求结果仍进缓存复用。
class ReferenceLoadCancelled implements Exception {
  const ReferenceLoadCancelled();

  @override
  String toString() => 'ReferenceLoadCancelled';
}

/// 一次引用加载的句柄。[cancel] 只释放本处等待：同一串号还有
/// 其他等待者时请求照常；无人等待且尚未发出时从队列里撤掉，
/// 快速滚动划过的引用不再白白占接口频率。
class ReferenceRequest {
  final Future<ReferenceWithData> future;

  final void Function() _release;

  bool _released = false;

  ReferenceRequest._(this.future, this._release);

  void cancel() {
    if (_released) return;
    _released = true;
    _release();
  }
}

class _ReferenceLoad {
  final int postId;

  final Future<ReferenceWithData> Function(int postId) fetcher;

  final int generation;

  /// 每处等待一个 Completer：取消只结束本处等待，
  /// 不影响等同一串号的其他地方。
  final Set<Completer<ReferenceWithData>> waiters = {};

  ReferenceLoadPriority priority;

  bool started = false;

  int attempts = 0;

  _ReferenceLoad({
    required this.postId,
    required this.fetcher,
    required this.generation,
    required this.priority,
  });
}

/// 引用串的统一加载入口：内存 LRU 缓存 + 同串号合并 + 全局队列限流。
///
/// 一页正文里自动展开的引用可能有几十条，旧实现会在同一帧全部
/// 发出，频率过高被服务端回 503，连带下一页也加载失败。现在所有
/// 引用请求都进同一个队列：最多 2 条并发、相邻两次发出至少间隔
/// 300ms，排队中的同串号只发一次；遇到 429/503 不立刻报错，
/// 全局冷却 1.5s、3s 后自动重试（共 3 次尝试），冷却期间其他
/// 引用也不发出。成功结果缓存 30 分钟，重复引用直接复用。
class ReferenceCache {
  static const int _maxEntries = 300;
  static const Duration _ttl = Duration(minutes: 30);
  static const int _defaultMaxConcurrent = 2;
  static const Duration _defaultMinStartInterval =
      Duration(milliseconds: 300);
  static const List<Duration> _defaultRateLimitRetryDelays = [
    Duration(milliseconds: 1500),
    Duration(milliseconds: 3000),
  ];

  static int _maxConcurrent = _defaultMaxConcurrent;
  static Duration _minStartInterval = _defaultMinStartInterval;
  static List<Duration> _rateLimitRetryDelays =
      _defaultRateLimitRetryDelays;

  static final LinkedHashMap<int, ({ReferenceWithData data, DateTime fetchedAt})>
      _cache = LinkedHashMap();

  /// 排队中和进行中的请求，同一串号永远只有一条
  static final Map<int, _ReferenceLoad> _inflight = {};
  static final List<_ReferenceLoad> _queue = [];
  static int _running = 0;
  static DateTime? _lastStartedAt;
  static DateTime? _cooldownUntil;
  static Timer? _pumpTimer;
  static int _generation = 0;

  static final ValueNotifier<int> _revision = ValueNotifier(0);

  /// 每有一条引用加载成功就 +1。之前加载失败的同串号引用靠它
  /// 得知缓存已补上，直接复用，不用逐条点重试。
  static ValueListenable<int> get revisionListenable => _revision;

  static ReferenceWithData? peek(int postId) {
    final entry = _cache.remove(postId);
    if (entry == null) return null;
    if (DateTime.now().difference(entry.fetchedAt) > _ttl) {
      return null;
    }
    _cache[postId] = entry;
    return entry.data;
  }

  /// 同一串号只请求一次：缓存命中直接返回，排队或进行中的请求
  /// 共享同一个 Future。[forceRefresh] 只绕过已完成的缓存，
  /// 不绕过排队/进行中的请求，避免多处同时点重试发重复请求。
  /// [fetcher] 仅供测试注入，生产走接口客户端。
  static ReferenceRequest acquire(
    int postId, {
    bool forceRefresh = false,
    Future<ReferenceWithData> Function(int postId)? fetcher,
    ReferenceLoadPriority priority = ReferenceLoadPriority.normal,
  }) {
    if (!forceRefresh) {
      final cached = peek(postId);
      if (cached != null) {
        return ReferenceRequest._(Future.value(cached), () {});
      }
    }

    final existing = _inflight[postId];
    if (existing != null) {
      if (priority == ReferenceLoadPriority.high &&
          existing.priority == ReferenceLoadPriority.normal) {
        existing.priority = ReferenceLoadPriority.high;
        if (_queue.remove(existing)) {
          _enqueue(existing);
        }
      }
      return _addWaiter(existing);
    }

    final load = _ReferenceLoad(
      postId: postId,
      fetcher: fetcher ??
          (id) => XdnmbClientService.to.client.xdnmbGetHtmlReference(id),
      generation: _generation,
      priority: priority,
    );
    _inflight[postId] = load;
    _enqueue(load);
    final request = _addWaiter(load);
    _pump();
    return request;
  }

  static ReferenceRequest _addWaiter(_ReferenceLoad load) {
    final completer = Completer<ReferenceWithData>();
    load.waiters.add(completer);
    return ReferenceRequest._(
      completer.future,
      () => _release(load, completer),
    );
  }

  static Future<ReferenceWithData> getOrFetch(
    int postId, {
    bool forceRefresh = false,
    Future<ReferenceWithData> Function(int postId)? fetcher,
    ReferenceLoadPriority priority = ReferenceLoadPriority.normal,
  }) =>
      acquire(
        postId,
        forceRefresh: forceRefresh,
        fetcher: fetcher,
        priority: priority,
      ).future;

  static void _enqueue(_ReferenceLoad load, {bool frontOfClass = false}) {
    if (load.priority == ReferenceLoadPriority.high) {
      if (frontOfClass) {
        _queue.insert(0, load);
      } else {
        final index = _queue.indexWhere(
          (queued) => queued.priority == ReferenceLoadPriority.normal,
        );
        _queue.insert(index < 0 ? _queue.length : index, load);
      }
    } else if (frontOfClass) {
      final index = _queue.indexWhere(
        (queued) => queued.priority == ReferenceLoadPriority.normal,
      );
      _queue.insert(index < 0 ? _queue.length : index, load);
    } else {
      _queue.add(load);
    }
  }

  static void _release(
    _ReferenceLoad load,
    Completer<ReferenceWithData> completer,
  ) {
    if (!load.waiters.remove(completer)) return;
    if (!completer.isCompleted) {
      completer.completeError(const ReferenceLoadCancelled());
    }
    // 无人等待且尚未发出：从队列撤掉，不占接口频率
    if (load.waiters.isEmpty && !load.started && _queue.remove(load)) {
      if (identical(_inflight[load.postId], load)) {
        _inflight.remove(load.postId);
      }
    }
  }

  static void _pump({bool timerDue = false}) {
    if (_pumpTimer?.isActive ?? false) return;
    while (_running < _maxConcurrent && _queue.isNotEmpty) {
      final now = DateTime.now();
      if (!timerDue) {
        DateTime? earliest;
        final lastStartedAt = _lastStartedAt;
        if (lastStartedAt != null) {
          earliest = lastStartedAt.add(_minStartInterval);
        }
        final cooldownUntil = _cooldownUntil;
        if (cooldownUntil != null &&
            (earliest == null || cooldownUntil.isAfter(earliest))) {
          earliest = cooldownUntil;
        }
        if (earliest != null && now.isBefore(earliest)) {
          final deadline = earliest;
          _pumpTimer = Timer(deadline.difference(now), () {
            _pumpTimer = null;
            // 定时器到点就是等够了，不再用墙钟复核（墙钟回拨或
            // 测试假时钟都会误判未到点反复重排）；但排队期间
            // 冷却被 503 延长过时，要按新冷却继续等。
            final cooldown = _cooldownUntil;
            _pump(timerDue: cooldown == null || !cooldown.isAfter(deadline));
          });
          return;
        }
      }
      timerDue = false;
      final load = _queue.removeAt(0);
      _lastStartedAt = now;
      unawaited(_run(load));
    }
  }

  static Future<void> _run(_ReferenceLoad load) async {
    load.started = true;
    _running++;
    bool requeued = false;
    try {
      load.attempts++;
      final result = await load.fetcher(load.postId);
      if (load.generation == _generation) {
        _store(load.postId, result);
      }
      for (final waiter in load.waiters) {
        if (!waiter.isCompleted) waiter.complete(result);
      }
    } catch (e, stackTrace) {
      if (load.generation == _generation &&
          _isRateLimited(e) &&
          load.attempts <= _rateLimitRetryDelays.length) {
        // 被限流时全局冷却：这条排回队首等冷却结束，其他引用
        // 在冷却期间也不发出，避免继续撞 503。
        _cooldownUntil =
            DateTime.now().add(_rateLimitRetryDelays[load.attempts - 1]);
        load.started = false;
        requeued = true;
        _enqueue(load, frontOfClass: true);
      } else {
        for (final waiter in load.waiters) {
          if (!waiter.isCompleted) waiter.completeError(e, stackTrace);
        }
      }
    } finally {
      if (load.generation == _generation) {
        _running--;
        if (!requeued && identical(_inflight[load.postId], load)) {
          _inflight.remove(load.postId);
        }
        _pump();
      }
    }
  }

  static bool _isRateLimited(Object e) =>
      e is HttpStatusException && (e.statusCode == 429 || e.statusCode == 503);

  static void _store(int postId, ReferenceWithData result) {
    _cache.remove(postId);
    _cache[postId] = (data: result, fetchedAt: DateTime.now());
    while (_cache.length > _maxEntries) {
      _cache.remove(_cache.keys.first);
    }
    _revision.value++;
  }

  static void clear() {
    _generation++;
    _pumpTimer?.cancel();
    _pumpTimer = null;
    _cache.clear();
    _inflight.clear();
    _queue.clear();
    _running = 0;
    _lastStartedAt = null;
    _cooldownUntil = null;
    _maxConcurrent = _defaultMaxConcurrent;
    _minStartInterval = _defaultMinStartInterval;
    _rateLimitRetryDelays = _defaultRateLimitRetryDelays;
  }

  @visibleForTesting
  static void configureForTest({
    int? maxConcurrent,
    Duration? minStartInterval,
    List<Duration>? rateLimitRetryDelays,
  }) {
    if (maxConcurrent != null) _maxConcurrent = maxConcurrent;
    if (minStartInterval != null) _minStartInterval = minStartInterval;
    if (rateLimitRetryDelays != null) {
      _rateLimitRetryDelays = List.of(rateLimitRetryDelays);
    }
  }

  @visibleForTesting
  static void seedForTest(int postId, ReferenceWithData data) {
    _store(postId, data);
  }
}

class _ReferenceDialog extends StatelessWidget {
  final PostBase post;

  final int? mainPostId;

  bool get _isMainPost => post.id == mainPostId;

  // ignore: unused_element
  const _ReferenceDialog({required this.post, this.mainPostId});

  @override
  Widget build(BuildContext context) {
    final PostBase? mainPost = _isMainPost ? post : null;

    return SimpleDialog(
      title: Text(post.id.toPostNumber()),
      children: [
        Report(post.id),
        CopyPostReference(post.id),
        CopyPostContent(post),
        if (mainPostId != null)
          NewTab(
              mainPostId: mainPostId!, mainPost: mainPost, text: '在新标签页打开原串'),
        if (mainPostId != null && !_isMainPost)
          CopyPostReference(mainPostId!, text: '复制原串主串串号引用'),
        if (mainPostId != null)
          NewTabBackground(
              mainPostId: mainPostId!, mainPost: mainPost, text: '在新标签页后台打开原串'),
      ],
    );
  }
}

/// 同时打开的引用对话框层数上限，防止引用套引用无限开对话框。
const int referenceDialogMaxDepth = 5;

int _openReferenceDialogCount = 0;

/// 当前同时挂载的非悬停引用对话框数，仅供测试核对上限计数。
@visibleForTesting
int get openReferenceDialogCount => _openReferenceDialogCount;

/// 打开引用对话框的统一入口：已达 [referenceDialogMaxDepth] 层时
/// 不再打开并提示，返回 false；成功打开返回 true。
/// 桌面悬停预览不走这里，也不计入层数。
bool tryOpenReferenceDialog({
  required int postId,
  int? mainPostId,
  String? poUserHash,
}) {
  if (_openReferenceDialogCount >= referenceDialogMaxDepth) {
    showToast('引用对话框已达上限');
    return false;
  }
  postListDialog(
    Center(
      child: ReferenceCard(
        postId: postId,
        mainPostId: mainPostId,
        poUserHash: poUserHash,
      ),
    ),
  );
  return true;
}

class ReferenceCard extends StatefulWidget {
  final int postId;

  /// 引用串的主串 ID（非被引用串）
  final int? mainPostId;

  final String? poUserHash;

  /// 是否作为桌面端鼠标悬停轻量预览浮层展示
  final bool isHoverPreview;

  /// 自定义关闭回调（悬停预览用于关闭 Overlay，默认走 postListBack）
  final VoidCallback? onClose;

  const ReferenceCard({
    super.key,
    required this.postId,
    this.mainPostId,
    this.poUserHash,
    this.isHoverPreview = false,
    this.onClose,
  });

  @override
  State<ReferenceCard> createState() => _ReferenceCardState();
}

class _ReferenceCardState extends State<ReferenceCard> {
  late Future<ReferenceWithData> _getReference;

  ReferenceRequest? _request;

  String? errorMessage;

  bool _countedAsDialog = false;

  void _syncDialogCount() {
    final shouldCount = !widget.isHoverPreview;
    if (shouldCount == _countedAsDialog) return;
    _countedAsDialog = shouldCount;
    _openReferenceDialogCount += shouldCount ? 1 : -1;
  }

  void _setGetReference({bool forceRefresh = false}) {
    debugPrint('获取串 ${widget.postId.toPostNumber()} 的引用');

    // 预览是用户主动打开的，优先于正文里自动展开的引用排队；
    // 卡片关掉时释放等待，排队中没发出的请求就此撤掉。
    _request?.cancel();
    _request = ReferenceCache.acquire(
      widget.postId,
      forceRefresh: forceRefresh,
      priority: ReferenceLoadPriority.high,
    );
    _getReference = _request!.future;
  }

  void _closeCard() {
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      postListBack();
    }
  }

  void _showReferenceContextMenu(
    BuildContext context,
    Offset globalPosition,
    PostBase post,
    int? mainPostId,
  ) {
    final bool isMainPost = post.id == mainPostId;
    final PostBase? mainPost = isMainPost ? post : null;
    showCursorContextMenu(
      context: context,
      globalPosition: globalPosition,
      header: post.id.toPostNumber(),
      items: [
        CursorContextMenuItem(
          icon: Icons.tag,
          label: '复制串号引用',
          onTap: () async {
            await Clipboard.setData(
              ClipboardData(text: post.id.toPostReference()),
            );
            showToast('已复制 ${post.id.toPostReference()}');
          },
        ),
        CursorContextMenuItem(
          icon: Icons.copy_outlined,
          label: '复制正文',
          onTap: () async {
            await Clipboard.setData(
              ClipboardData(text: htmlToPlainText(context, post.content)),
            );
            showToast('已复制内容');
          },
        ),
        if (mainPostId != null)
          CursorContextMenuItem(
            icon: Icons.tab_outlined,
            label: '在新标签页打开原串',
            dividerBefore: true,
            onTap: () {
              _closeCard();
              openNewTab(
                ThreadController(id: mainPostId, page: 1, mainPost: mainPost),
              );
              showToast('已在新标签页打开 ${mainPostId.toPostNumber()}');
            },
          ),
        if (mainPostId != null)
          CursorContextMenuItem(
            icon: Icons.open_in_new,
            label: '在新标签页后台打开原串',
            onTap: () {
              openNewTabBackground(
                ThreadController(id: mainPostId, page: 1, mainPost: mainPost),
              );
              showToast('已在新标签页后台打开 ${mainPostId.toPostNumber()}');
            },
          ),
        CursorContextMenuItem(
          icon: Icons.flag_outlined,
          label: '举报',
          dividerBefore: true,
          isDestructive: true,
          onTap: () {
            _closeCard();
            AppRoutes.toEditPost(
              postListType: PostListType.forum,
              id: EditPost.dutyRoomId,
              forumId: EditPost.dutyRoomId,
              content: '${post.id.toPostReference()}\n',
            );
          },
        ),
      ],
    );
  }

  @override
  void initState() {
    super.initState();

    _syncDialogCount();
    _setGetReference();
  }

  @override
  void didUpdateWidget(covariant ReferenceCard oldWidget) {
    super.didUpdateWidget(oldWidget);

    _syncDialogCount();
    if (widget.postId != oldWidget.postId) {
      _setGetReference();
    }
  }

  @override
  void dispose() {
    if (_countedAsDialog) {
      _countedAsDialog = false;
      _openReferenceDialogCount--;
    }
    _request?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    Widget buildInner(BoxConstraints constraints) => Stack(
          children: [
            // 右侧只留与左侧对称的 6，关闭按钮的预留只加在标题行
            // （headerEndPadding），正文区右侧占满到卡片内边缘。
            Padding(
              padding: const EdgeInsets.fromLTRB(6.0, 6.0, 6.0, 6.0),
              child: FutureBuilder<ReferenceWithData>(
                future: _getReference,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.done &&
                      snapshot.hasData) {
                    final referenceData = snapshot.data!;
                    final reference = referenceData.reference;
                    final data = referenceData.data;
                    final mainPostId = data.mainPostId;

                    return ListenBuilder(
                      listenable:
                          BlacklistService.to.postAndUserBlacklistNotifier,
                      builder: (context, child) {
                        final isVisible = (!reference.isBlocked()).obs;

                        return Obx(
                          () => isVisible.value
                              ? Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    PostInkWell(
                                      post: reference,
                                      poUserHash: widget.poUserHash,
                                      onTapLink: (context, link, text) =>
                                          parseUrl(
                                              url: link,
                                              mainPostId: widget.mainPostId,
                                              poUserHash: widget.poUserHash),
                                      canTapHiddenText: true,
                                      expandReferences: !widget.isHoverPreview,
                                      headerEndPadding: 30.0,
                                      showPostTags: false,
                                      allowShowLargeImageInPlace: false,
                                      showForumName: false,
                                      showReplyCount: false,
                                      showPoTag: true,
                                      contentMaxHeight: widget.isHoverPreview
                                          ? 260.0
                                          : constraints.maxHeight * 0.56,
                                      onTap: (post) {},
                                      onLongPress: (post) => postListDialog(
                                          _ReferenceDialog(
                                              post: post,
                                              mainPostId: mainPostId)),
                                      onSecondaryTapUp: (post, pos) =>
                                          _showReferenceContextMenu(
                                        context,
                                        pos,
                                        post,
                                        mainPostId,
                                      ),
                                      mouseCursor: SystemMouseCursors.basic,
                                      hoverColor: theme.cardColor,
                                    ),
                                    if (mainPostId != null &&
                                        mainPostId != widget.mainPostId)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                            right: 6.0, bottom: 4.0),
                                        child: TextButton.icon(
                                          onPressed: () {
                                            final bool background =
                                                DesktopInteractionHub
                                                    .isCtrlOrMetaPressed();
                                            if (widget.isHoverPreview) {
                                              _closeCard();
                                            } else {
                                              popAllPopup();
                                            }
                                            if (background) {
                                              openNewTabBackground(
                                                ThreadController(
                                                  id: mainPostId,
                                                  page: data.page ?? 1,
                                                  mainPost:
                                                      reference.id == mainPostId
                                                          ? reference
                                                          : null,
                                                  jumpToId: (!data.isMainPost &&
                                                          data.page != null)
                                                      ? reference.id
                                                      : null,
                                                ),
                                              );
                                              showToast(
                                                '已在新标签页后台打开 ${mainPostId.toPostNumber()}',
                                              );
                                            } else {
                                              AppRoutes.toThread(
                                                mainPostId: mainPostId,
                                                page: data.page ?? 1,
                                                jumpToId: (!data.isMainPost &&
                                                        data.page != null)
                                                    ? reference.id
                                                    : null,
                                                mainPost:
                                                    reference.id == mainPostId
                                                        ? reference
                                                        : null,
                                              );
                                            }
                                          },
                                          icon: const Icon(
                                              Icons.open_in_new,
                                              size: 15.0),
                                          label: const Text('跳转原串'),
                                        ),
                                      ),
                                  ],
                                )
                              : Padding(
                                  padding: const EdgeInsets.all(14.0),
                                  child: GestureDetector(
                                    onTap: () => isVisible.value = true,
                                    child: const Text(
                                      '本串已被屏蔽，点击查看内容',
                                      style: AppTheme.boldRed,
                                    ),
                                  ),
                                ),
                        );
                      },
                    );
                  }

                  if (snapshot.connectionState == ConnectionState.done &&
                      snapshot.hasError) {
                    final error = exceptionMessage(snapshot.error!);
                    if (!widget.isHoverPreview && error != errorMessage) {
                      showToast(error);
                      errorMessage = error;
                    }

                    return Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: GestureDetector(
                        onTap: () {
                          if (mounted) {
                            setState(() {
                              errorMessage = null;
                              _setGetReference(forceRefresh: true);
                            });
                          }
                        },
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('错误：$error', style: AppTheme.boldRed),
                            const SizedBox(height: 4.0),
                            const Text('加载失败，点击重试', style: AppTheme.boldRed),
                          ],
                        ),
                      ),
                    );
                  }

                  return Padding(
                    padding: EdgeInsets.all(widget.isHoverPreview ? 18.0 : 24.0),
                    child: const Center(
                      child: SizedBox(
                        width: 22.0,
                        height: 22.0,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      ),
                    ),
                  );
                },
              ),
            ),
            Positioned(
              top: 2.0,
              right: 2.0,
              child: IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '关闭',
                icon: const Icon(Icons.close, size: 18.0),
                onPressed: _closeCard,
              ),
            ),
          ],
        );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (widget.isHoverPreview) {
          return buildInner(constraints);
        }
        return ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppResponsive.wideDialogMaxWidth + 40.0,
          ),
          child: Card(
            margin:
                const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
            elevation: 8.0,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.dialogRadius),
              side: BorderSide(
                color:
                    theme.dividerColor.withValues(alpha: isDark ? 0.45 : 0.3),
              ),
            ),
            child: buildInner(constraints),
          ),
        );
      },
    );
  }
}
