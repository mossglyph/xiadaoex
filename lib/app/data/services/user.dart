import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../../utils/backup.dart';
import '../../utils/toast.dart';
import '../../widgets/listenable.dart';
import '../models/cookie.dart';
import '../models/hive.dart';
import '../models/user.dart';
import '../services/xdnmb_client.dart';

class _CookieData {
  String? note;

  Color color;

  _CookieData.fromCookieData(CookieData cookie)
      : note = cookie.note,
        color = cookie.color;
}

class UserService extends GetxService {
  static const String _secureKey = 'xdnmbUserData';

  static final UserService to = Get.find<UserService>();

  late final Box _userBox;

  late final Box<CookieData> _cookiesBox;

  /// 存放被删除的饼干
  late final Box<CookieData> _deletedCookiesBox;

  final RxBool isReady = false.obs;

  bool canGetCookie = false;

  final RxInt currentCookiesNum = 0.obs;

  final RxInt totalCookiesNum = 0.obs;

  final HashMap<String, _CookieData> _cookieMap = HashMap();

  final Notifier cookieNotifier = Notifier();

  /// 用户帐号 cookie
  String? get userCookie => _userBox.get(User.userCookie);

  set userCookie(String? userCookie) =>
      _userBox.put(User.userCookie, userCookie);

  /// 用户帐号 cookie 的过期日期
  DateTime? get userCookieExpireDate => _userBox.get(User.userCookieExpireDate);

  set userCookieExpireDate(DateTime? dateTime) =>
      _userBox.put(User.userCookieExpireDate, dateTime);

  /// 浏览用的饼干
  CookieData? get browseCookie => _userBox.get(User.browseCookie);

  set browseCookie(CookieData? browseCookie) =>
      _userBox.put(User.browseCookie, browseCookie);

  /// 发串用的饼干
  CookieData? get postCookie => _userBox.get(User.postCookie);

  set postCookie(CookieData? postCookie) =>
      _userBox.put(User.postCookie, postCookie);

  bool get isLogin => userCookie != null;

  bool? get isUserCookieExpired => userCookieExpireDate != null
      ? DateTime.now().isAfter(userCookieExpireDate!)
      : null;

  bool get isUserCookieValid => isLogin && !(isUserCookieExpired ?? true);

  bool get hasBrowseCookie => browseCookie != null;

  bool get hasPostCookie => postCookie != null;

  Iterable<CookieData> get xdnmbCookies => _cookiesBox.values;

  bool get hasXdnmbCookie => _cookiesBox.isNotEmpty;

  late final ValueListenable<Box> userCookieListenable;

  late final ValueListenable<Box> browseCookieListenable;

  late final ValueListenable<Box> postCookieListenable;

  late final ValueListenable<Box<CookieData>> cookiesListenable;

  late final StreamSubscription<BoxEvent> _userCookieSubscription;

  late final StreamSubscription<BoxEvent> _browseCookieSubscription;

  late final StreamSubscription<BoxEvent> _cookiesBoxSubscription;

  void _updateClient() {
    final client = XdnmbClientService.to.client;

    if (isLogin) {
      client.xdnmbUserCookie = HttpCookie.fromSetCookieValue(userCookie!);
    }
    if (hasBrowseCookie) {
      client.xdnmbCookie = XdnmbCookie(browseCookie!.userHash,
          name: browseCookie!.name, id: browseCookie?.id);
    }
  }

  void _updateBrowseCookie() {
    if (hasXdnmbCookie) {
      if (!xdnmbCookies
          .any((cookie) => cookie.userHash == browseCookie?.userHash)) {
        browseCookie = _cookiesBox.getAt(0)!.copy();
      }
    } else {
      browseCookie = null;
    }
  }

  void _updatePostCookie() {
    if (hasXdnmbCookie) {
      if (!xdnmbCookies
          .any((cookie) => cookie.userHash == postCookie?.userHash)) {
        postCookie = _cookiesBox.getAt(0)!.copy();
      }
    } else {
      postCookie = null;
    }
  }

  void _updateCookieMap() {
    _cookieMap.clear();
    _cookieMap.addEntries(_deletedCookiesBox.values
        .followedBy(xdnmbCookies)
        .map((cookie) =>
            MapEntry(cookie.name, _CookieData.fromCookieData(cookie))));

    cookieNotifier.notify();
  }

  void _addCookieInMap(CookieData cookie) {
    _cookieMap[cookie.name] = _CookieData.fromCookieData(cookie);

    cookieNotifier.notify();
  }

  void _setCookieNoteInMap(String name, String? note) {
    _cookieMap.update(name, (cookie) => cookie..note = note);

    cookieNotifier.notify();
  }

  void _setCookieColorInMap(String name, Color color) {
    _cookieMap.update(name, (cookie) => cookie..color = color);

    cookieNotifier.notify();
  }

  Future<void> login(
      {required String email,
      required String password,
      required String verify}) async {
    final client = XdnmbClientService.to.client;
    if (client.isLogin) {
      debugPrint('XdnmbClient 已经登陆过了');
    }

    try {
      await client.userLogin(email: email, password: password, verify: verify);
      if (client.isLogin) {
        userCookie = client.xdnmbUserCookie!.toString();
        userCookieExpireDate = client.xdnmbUserCookie!.expires;
      }
    } catch (e) {
      logout();
      rethrow;
    }
  }

  void logout() {
    userCookie = null;
    userCookieExpireDate = null;
  }

  Future<void> updateCookies() async {
    debugPrint('开始更新饼干');

    final client = XdnmbClientService.to.client;
    if (!isUserCookieValid) {
      debugPrint('没有登陆或者登陆过期无法获取饼干');
      return;
    }
    if (isLogin && !client.isLogin) {
      debugPrint('XdnmbClient 没有设置 userCookie');
      _updateClient();
    }

    final list = await client.getCookiesList();
    canGetCookie = list.canGetCookie;
    currentCookiesNum.value = list.currentCookiesNum;
    totalCookiesNum.value = list.totalCookiesNum;

    final normal = <CookieData>[];
    for (final cookieId in list.cookiesIdList) {
      if (!xdnmbCookies.any((cookie) {
        if (cookie.id == cookieId) {
          normal.add(cookie.copy());
          return true;
        }
        return false;
      })) {
        normal.add(CookieData.fromXdnmbCookie(
            cookie: await client.getCookie(cookieId)));
      }
    }

    final deprecated = <CookieData>[];
    for (final cookie in xdnmbCookies) {
      if (normal.any((cookie_) => cookie_.userHash == cookie.userHash)) {
        if (cookie.id == null) {
          final cookie_ = normal
              .firstWhere((cookie_) => cookie_.userHash == cookie.userHash);
          cookie_.note = cookie.note;
          cookie_.lastPostTime = cookie.lastPostTime;
          cookie_.colorValue = cookie.colorValue;
        }
      } else {
        deprecated.add(cookie.deprecate());
      }
    }

    await _cookiesBox.clear();
    await _cookiesBox.addAll(normal.followedBy(deprecated));

    _updateCookieMap();
  }

  /// 返回`true`说明添加成功，返回`false`说明已存在该饼干
  Future<bool> addCookie(
      {required String name, required String userHash, String? note}) async {
    if (xdnmbCookies
        .any((cookie) => cookie.name == name || cookie.userHash == userHash)) {
      return false;
    }

    final cookie = CookieData(name: name, userHash: userHash, note: note);
    await _cookiesBox.add(cookie);
    _addCookieInMap(cookie);

    return true;
  }

  Future<void> addNewCookie(String verify) async {
    await XdnmbClientService.to.client.getNewCookie(verify: verify);
    await updateCookies();
  }

  Future<void> deleteCookie(CookieData cookie) async {
    await cookie.delete();

    try {
      await _deletedCookiesBox.put(cookie.name, cookie.deleted());
    } catch (e) {
      showToast('存储被删除的饼干失败：$e');
    }
  }

  Future<void> updateLastPostTime() async {
    for (final cookie in xdnmbCookies) {
      if (cookie.userHash == postCookie?.userHash) {
        await cookie.setLastPostTime(DateTime.now());
      }
    }
  }

  Color? getCookieColor(String name) => _cookieMap[name]?.color;

  String? getCookieNote(String name) => _cookieMap[name]?.note;

  Future<void> setCookieNote(CookieData cookie, String? note) async {
    await cookie.editNote(note);
    _setCookieNoteInMap(cookie.name, note);
  }

  Future<void> setCookieColor(CookieData cookie, Color color) async {
    await cookie.setColor(color);
    _setCookieColorInMap(cookie.name, color);
  }

  @override
  void onInit() async {
    super.onInit();

    late final List<int> key;
    try {
      const storage = FlutterSecureStorage();
      if (await storage.containsKey(key: _secureKey)) {
        final storageKey = await storage.read(key: _secureKey);
        if (storageKey != null) {
          key = base64.decode(storageKey);
        } else {
          key = Hive.generateSecureKey();
          await storage.write(key: _secureKey, value: base64.encode(key));
        }
      } else {
        key = Hive.generateSecureKey();
        await storage.write(key: _secureKey, value: base64.encode(key));
      }
    } catch (e) {
      debugPrint('安全存储不可用（例如非 HTTPS 的局域网 H5 环境），回退至本地存储密钥：$e');
      final fallbackBox = await Hive.openBox(HiveBoxName.webLocalSecret);
      final existing = fallbackBox.get(_secureKey) as String?;
      if (existing != null) {
        key = base64.decode(existing);
      } else {
        key = Hive.generateSecureKey();
        await fallbackBox.put(_secureKey, base64.encode(key));
      }
    }

    _userBox = await Hive.openBox(HiveBoxName.user,
        encryptionCipher: HiveAesCipher(key));
    _cookiesBox = await Hive.openBox<CookieData>(HiveBoxName.cookies,
        encryptionCipher: HiveAesCipher(key));
    _deletedCookiesBox = await Hive.openBox<CookieData>(
        HiveBoxName.deletedCookies,
        encryptionCipher: HiveAesCipher(key));

    _updateClient();
    _updateCookieMap();

    _userCookieSubscription =
        _userBox.watch(key: User.userCookie).listen((event) {
      debugPrint('userCookie change');
      final cookie = event.value as String?;
      XdnmbClientService.to.client.xdnmbUserCookie =
          cookie != null ? HttpCookie.fromSetCookieValue(cookie) : null;
    });

    _browseCookieSubscription =
        _userBox.watch(key: User.browseCookie).listen((event) {
      debugPrint('browseCookie change');
      final cookie = event.value as CookieData?;
      XdnmbClientService.to.client.xdnmbCookie = cookie != null
          ? XdnmbCookie(cookie.userHash, name: cookie.name, id: cookie.id)
          : null;
    });

    _updateBrowseCookie();
    _updatePostCookie();
    _cookiesBoxSubscription = _cookiesBox.watch().listen((event) {
      debugPrint('_cookiesBox change');
      _updateBrowseCookie();
      _updatePostCookie();
    });

    userCookieListenable = _userBox.listenable(keys: [User.userCookie]);
    browseCookieListenable = _userBox.listenable(keys: [User.browseCookie]);
    postCookieListenable = _userBox.listenable(keys: [User.postCookie]);
    cookiesListenable = _cookiesBox.listenable();

    isReady.value = true;
    debugPrint('读取用户数据成功');
  }

  @override
  void onClose() async {
    cookieNotifier.dispose();
    await _userCookieSubscription.cancel();
    await _browseCookieSubscription.cancel();
    await _cookiesBoxSubscription.cancel();
    await _userBox.close();
    await _cookiesBox.close();
    await _deletedCookiesBox.close();
    isReady.value = false;

    super.onClose();
  }
}


/// 饼干记录只留备注、颜色和已删除标记，不带 userHash 等凭据本体。
Map<String, dynamic> _cookieToRecord(CookieData cookie,
        {required bool deleted}) =>
    {
      'name': cookie.name,
      'note': cookie.note,
      'colorValue': cookie.colorValue,
      'isDeprecated': cookie.isDeprecated,
      'deleted': deleted,
    };

class CookiesBackupData extends BackupData {
  final List<Map<String, dynamic>> Function()? _records;

  @override
  String get title => '饼干备注和颜色';

  @override
  String get itemId => BackupItemId.cookies;

  @override
  List<String> get encodings => backupEncodings();

  CookiesBackupData({List<Map<String, dynamic>> Function()? records})
      : _records = records;

  @override
  Future<Map<String, dynamic>> jsonData() async => {
        'records': _records?.call() ??
            [
              for (final cookie in UserService.to._cookiesBox.values)
                _cookieToRecord(cookie, deleted: false),
              for (final cookie in UserService.to._deletedCookiesBox.values)
                _cookieToRecord(cookie, deleted: true),
            ],
      };

  @override
  Future<void> backup(String dir) async {
    await writeBackupJsonFile(dir, itemId, await jsonData());
    if (kIsWeb) {
      progress = 1.0;
      return;
    }
    final user = UserService.to;

    await deleteHiveBackupFile(HiveBoxName.cookies);
    await deleteHiveBackupLockFile(HiveBoxName.cookies);
    await deleteHiveBackupFile(HiveBoxName.deletedCookies);
    await deleteHiveBackupLockFile(HiveBoxName.deletedCookies);

    final cookiesBox =
        await Hive.openBox<CookieData>(hiveBackupName(HiveBoxName.cookies));
    await cookiesBox.putAll({
      for (final cookie in user._cookiesBox.values)
        cookie.name: cookie.deleted(),
    });
    await cookiesBox.close();
    progress = 0.25;

    final cookiesBackupFile = hiveBackupFile(HiveBoxName.cookies);
    await cookiesBackupFile
        .copy(hiveBackupFilePathInDir(dir, HiveBoxName.cookies));
    await cookiesBackupFile.delete();
    await deleteHiveBackupLockFile(HiveBoxName.cookies);
    progress = 0.5;

    final deletedCookiesBox = await Hive.openBox<CookieData>(
        hiveBackupName(HiveBoxName.deletedCookies));
    await deletedCookiesBox.putAll({
      for (final cookie in user._deletedCookiesBox.values)
        cookie.name: cookie.deleted(),
    });
    await deletedCookiesBox.close();
    progress = 0.75;

    final deletedCookiesBackupFile = hiveBackupFile(HiveBoxName.deletedCookies);
    await deletedCookiesBackupFile
        .copy(hiveBackupFilePathInDir(dir, HiveBoxName.deletedCookies));
    await deletedCookiesBackupFile.delete();
    await deleteHiveBackupLockFile(HiveBoxName.deletedCookies);
    progress = 1.0;
  }
}

class CookiesRestoreData extends RestoreData {
  final RestoreFixture? _fixture;

  @override
  String get title => '饼干备注和颜色';

  @override
  String get subTitle => '会覆盖现有饼干的备注和颜色';

  @override
  String get itemId => BackupItemId.cookies;

  CookiesRestoreData({RestoreFixture? fixture}) : _fixture = fixture;

  Future<({ValidatedRecords? data, String? error, String? note})> _source(
      BackupPackage pkg) async {
    final section = backupJsonSection(pkg, itemId: itemId);
    String? note;
    if (section.present && !section.corrupt) {
      final data = validateRecordSection(section.section, validateCookieRecord);
      if (data != null) return (data: data, error: null, note: null);
      return (data: null, error: corruptBackupItemReason, note: null);
    }
    if (section.corrupt) {
      note = 'JSON 数据损坏，已改用原生格式数据。';
    }
    if (pkg.entryBytes(itemId, BackupEncoding.hive) == null) {
      return (
        data: null,
        error:
            section.corrupt ? corruptBackupItemReason : missingBackupItemReason,
        note: null
      );
    }
    if (kIsWeb) {
      return (data: null, error: nativeOnlyBackupItemReason, note: null);
    }
    final dir = pkg.extractedDir;
    if (dir == null) {
      return (data: null, error: '备份包还没有解压，无法读取原生格式数据。', note: null);
    }
    try {
      return (data: await _readHiveCookies(dir), error: null, note: note);
    } catch (_) {
      return (data: null, error: corruptBackupItemReason, note: null);
    }
  }

  /// 读旧 Hive 饼干记录；凭据本体不进记录，最后发串时间
  /// 只在旧格式路径内部保留合并语义。
  Future<ValidatedRecords> _readHiveCookies(String dir) async {
    final records = <Map<String, dynamic>>[];
    Future<void> readBox(String boxName, bool deleted) async {
      if (!await hiveBackupFileInDir(dir, boxName).exists()) return;
      final box =
          await Hive.openBox<CookieData>(hiveBackupName(boxName), path: dir);
      try {
        for (final cookie in box.values) {
          records.add({
            ..._cookieToRecord(cookie, deleted: deleted),
            'lastPostTime': cookie.lastPostTime?.millisecondsSinceEpoch,
          });
        }
      } finally {
        await box.close();
        await deleteHiveBackupLockFileInDir(dir, boxName);
      }
    }

    await readBox(HiveBoxName.deletedCookies, true);
    await readBox(HiveBoxName.cookies, false);
    final validated = validateRecordSection(records, validateCookieRecord)!;
    // 把旧格式的最后发串时间带回记录，JSON 路径没有这一项。
    final lastPostTimes = {
      for (final record in records)
        record['name'] as String: record['lastPostTime'],
    };
    for (final record in validated.records) {
      record['lastPostTime'] = lastPostTimes[record['name']];
    }
    return validated;
  }

  @override
  Future<RestorePreflight> preflight(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final reason = pkg.incompatibilityReason(itemId);
    if (reason != null) {
      return RestorePreflight(
          itemId: itemId, title: title, incompatibleReason: reason);
    }
    final source = await _source(pkg);
    return RestorePreflight(
      itemId: itemId,
      title: title,
      importableCount: source.data?.records.length ?? 0,
      skippedCount: source.data?.skipped ?? 0,
      incompatibleReason: source.error,
      note: source.note,
    );
  }

  Future<RestoreOutcome> _apply(ValidatedRecords data) async {
    if (_fixture != null) return _fixture.apply(data.records);
    final user = UserService.to;
    final cookiesByName = {
      for (final cookie in user._cookiesBox.values) cookie.name: cookie,
    };
    final deletedByName = {
      for (final cookie in user._deletedCookiesBox.values) cookie.name: cookie,
    };
    final addToDeleted = <String, CookieData>{};
    var imported = 0;

    for (final record in data.records) {
      final name = record['name'] as String;
      final note = record['note'] as String?;
      final colorValue = record['colorValue'] as int;
      final existing = cookiesByName[name] ?? deletedByName[name];
      if (existing != null) {
        var isChanged = false;
        if ((note?.isNotEmpty ?? false) && note != existing.note) {
          existing.note = note;
          isChanged = true;
        }
        if (colorValue != CookieData.defaultColor &&
            existing.colorValue != colorValue) {
          existing.colorValue = colorValue;
          isChanged = true;
        }
        final lastPostTime = asEpochMillis(record['lastPostTime']);
        if (lastPostTime != null) {
          final time =
              DateTime.fromMillisecondsSinceEpoch(lastPostTime, isUtc: true);
          if (existing.lastPostTime == null ||
              existing.lastPostTime!.isBefore(time)) {
            existing.lastPostTime = time;
            isChanged = true;
          }
        }
        if (isChanged) await existing.save();
      } else {
        // 名字对不上现有饼干，进已删除饼干列表，只留备注和颜色。
        addToDeleted[name] = CookieData(
          name: name,
          userHash: '',
          isDeprecated: record['isDeprecated'] as bool? ?? false,
          note: note,
          colorValue: colorValue,
        );
      }
      imported++;
    }

    if (addToDeleted.isNotEmpty) {
      await user._deletedCookiesBox.putAll(addToDeleted);
    }
    user._updateCookieMap();
    progress = 1.0;
    return RestoreOutcome(
      itemId: itemId,
      importedCount: imported,
      skippedCount: data.skipped,
    );
  }

  @override
  Future<RestoreOutcome> applyPackage(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final source = await _source(pkg);
    if (source.data == null) {
      return RestoreOutcome(itemId: itemId, failureReason: source.error);
    }
    return _apply(source.data!);
  }

  @override
  Future<Object?> snapshot() async {
    if (_fixture != null) return _fixture.snapshot?.call();
    final user = UserService.to;
    return (
      cookies: {
        for (final e in user._cookiesBox.toMap().entries)
          e.key: e.value.copy(),
      },
      deletedCookies: {
        for (final e in user._deletedCookiesBox.toMap().entries)
          e.key: e.value.copy(),
      },
    );
  }

  @override
  Future<void> rollback(Object? snapshot) async {
    if (_fixture != null) {
      await _fixture.rollback?.call(snapshot);
      return;
    }
    if (snapshot
        is ({
          Map<dynamic, CookieData> cookies,
          Map<dynamic, CookieData> deletedCookies
        })) {
      final user = UserService.to;
      await user._cookiesBox.clear();
      await user._cookiesBox.putAll(snapshot.cookies);
      await user._deletedCookiesBox.clear();
      await user._deletedCookiesBox.putAll(snapshot.deletedCookies);
      user._updateCookieMap();
    }
  }

  @override
  Future<bool> canRestore(String dir) async =>
      await hiveBackupFileInDir(dir, HiveBoxName.cookies).exists() ||
      await hiveBackupFileInDir(dir, HiveBoxName.deletedCookies).exists();

  @override
  Future<void> restore(String dir) async {
    final data = await _readHiveCookies(dir);
    await _apply(data);
  }
}
