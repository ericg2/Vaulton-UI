import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vaulton/core/api_client.dart';
import 'package:vaulton/core/models.dart';
import 'package:vaulton/core/providers.dart';
import 'package:vaulton/core/session.dart';
import 'package:vaulton/core/vaulton.dart';

/// Shared fake API boundary for widget tests that do not need a real backend.
///
/// Tests override only the methods their screen exercises; the base returns
/// empty collections so unrelated background refresh calls stay deterministic.
class FakeVaulton extends Vaulton {
  FakeVaulton({List<Root> roots = const [], List<Point> points = const []})
    : rootList = [...roots],
      dataList = [...points],
      super(ApiClient(SessionStore()));

  List<Root> rootList;
  List<Point> dataList;
  List<Point> repoList = [];

  @override
  Future<Paged<Root>> roots({
    String? search,
    String? cursor,
    int limit = 50,
  }) async => Paged(rootList, null, false);

  @override
  Future<Paged<Point>> datas({
    String? rootId,
    String? search,
    String? cursor,
    int limit = 100,
  }) async => Paged(dataList, null, false);

  @override
  Future<Paged<Point>> repos({
    String? rootId,
    String? search,
    String? cursor,
    int limit = 100,
  }) async => Paged(repoList, null, false);
}

/// Default signed-in account for widget tests that do not exercise permissions.
UserAccount testUser({
  String id = 'u1',
  String userName = 'alice',
  List<String> scopes = const [],
}) => UserAccount(
  id: id,
  userName: userName,
  scopes: scopes,
  mustChangePassword: false,
  isLockedOut: false,
  emailNotifications: false,
);

/// Wraps a screen with the app's provider overrides and a fake API boundary.
Future<Widget> pumpTestApp(
  Widget page, {
  required Vaulton api,
  UserAccount? user,
  Map<String, Object> prefs = const {},
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  return ProviderScope(
    overrides: [
      prefsProvider.overrideWithValue(await SharedPreferences.getInstance()),
      sessionProvider.overrideWithValue(SessionStore()),
      vaultonProvider.overrideWithValue(api),
      userProvider.overrideWithValue(user ?? testUser()),
    ],
    child: MaterialApp(home: page),
  );
}
