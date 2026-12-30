import 'dart:async';

import 'package:dio/dio.dart';

import 'api_client.dart';
import 'models.dart';
import 'session.dart';
import 'workflow_models.dart';

String _e(String s) => Uri.encodeComponent(s);

/// Typed wrapper around every endpoint of the Vaulton API.
class Vaulton {
  Vaulton(this.api);
  final ApiClient api;
  Dio get _d => api.dio;

  Future<dynamic> _req(
    String method,
    String path, {
    Map<String, dynamic>? q,
    Object? body,
    bool noAuth = false,
    CancelToken? cancelToken,
  }) async {
    try {
      final query = <String, dynamic>{};
      q?.forEach((k, v) {
        if (v != null && !(v is String && v.isEmpty)) query[k] = v;
      });
      final r = await _d.request(
        path,
        data: body,
        queryParameters: query,
        cancelToken: cancelToken,
        options: Options(method: method, extra: {if (noAuth) 'noAuth': true}),
      );
      return r.data;
    } catch (e) {
      throw ApiException.from(e);
    }
  }

  /// The API expects `Asc` / `Desc`.
  static String? _ord(String? o) => (o == null || o.isEmpty)
      ? null
      : '${o[0].toUpperCase()}${o.substring(1).toLowerCase()}';

  Map<String, dynamic> _pg(
    String? cursor,
    int limit,
    String? order, [
    Map<String, dynamic>? more,
  ]) => {
    'cursor': cursor,
    'limit': limit.clamp(1, 200),
    'order': _ord(order),
    ...?more,
  };

  // ---------------------------------------------------------------- auth
  Future<AuthTokens> signIn(
    String user,
    String pass, {
    String? newPassword,
    String? twoFactorCode,
    CancelToken? cancelToken,
  }) async {
    final newPw = (newPassword?.isNotEmpty ?? false) ? newPassword : null;
    final otp = (twoFactorCode?.isNotEmpty ?? false) ? twoFactorCode : null;
    final d = await _req(
      'POST',
      '/auth/token',
      body: {
        'username': user,
        'password': pass,
        'newPassword': ?newPw,
        'twoFactorCode': ?otp,
      },
      noAuth: true,
      cancelToken: cancelToken,
    );
    throwIfCancelled(cancelToken);
    return AuthTokens.fromJson(toJson(d));
  }

  Future<void> signOut({
    String? refreshToken,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final rt = refreshToken ?? api.session.refreshToken;
    if (rt == null) return;
    try {
      await _req(
        'POST',
        '/auth/logout',
        body: {'refreshToken': rt},
        noAuth: true,
      ).timeout(timeout);
    } catch (_) {
      // Local sign-out must still succeed when the server is offline.
    }
  }

  Future<void> logoutAll() => _req('POST', '/auth/logout-all');

  /// The detailed health report is written with an HTTP 503 when the server is
  /// degraded or unhealthy, so keep the response body instead of throwing.
  Future<Json> healthStatus() async {
    try {
      final r = await _d.request(
        '/health/status',
        options: Options(method: 'GET', validateStatus: (_) => true),
      );
      return toJson(r.data);
    } catch (e) {
      throw ApiException.from(e);
    }
  }

  Future<Json> wakeConfig({CancelToken? cancelToken}) async =>
      toJson(await _req('GET', '/wake/config', cancelToken: cancelToken));

  Future<AuthTokens> changePassword(String current, String next) async {
    final d = await _req(
      'POST',
      '/auth/change-password',
      body: {'currentPassword': current, 'newPassword': next},
    );
    return AuthTokens.fromJson(toJson(d));
  }

  // ------------------------------------------------------------ two-factor
  Future<Json> twoFactorStatus() async =>
      toJson(await _req('GET', '/auth/2fa'));
  Future<Json> setupTwoFactor() async =>
      toJson(await _req('POST', '/auth/2fa/setup'));
  Future<List<String>> enableTwoFactor(String code) async {
    final d = toJson(
      await _req('POST', '/auth/2fa/enable', body: {'code': code}),
    );
    return (d['recoveryCodes'] as List).map((e) => '$e').toList();
  }

  Future<List<String>> regenerateRecoveryCodes(String password) async {
    final d = toJson(
      await _req(
        'POST',
        '/auth/2fa/recovery-codes',
        body: {'password': password},
      ),
    );
    return (d['recoveryCodes'] as List).map((e) => '$e').toList();
  }

  Future<void> disableTwoFactor(String password, String code) => _req(
    'POST',
    '/auth/2fa/disable',
    body: {'password': password, 'code': code},
  );

  // -------------------------------------------------------------- passkeys
  Future<List<Json>> listPasskeys() async =>
      (await _req('GET', '/auth/passkeys') as List).map(toJson).toList();
  Future<Json> passkeyRegisterOptions() async =>
      toJson(await _req('POST', '/auth/passkeys/register/options'));
  Future<Json> passkeyRegisterVerify({
    required String challengeId,
    required String credentialId,
    required String clientDataJson,
    required String attestationObject,
    String? name,
    List<String>? transports,
  }) async => toJson(
    await _req(
      'POST',
      '/auth/passkeys/register/verify',
      body: {
        'challengeId': challengeId,
        'credentialId': credentialId,
        'clientDataJson': clientDataJson,
        'attestationObject': attestationObject,
        'name': ?name,
        'transports': ?transports,
      },
    ),
  );
  Future<Json> renamePasskey(String id, String name) async => toJson(
    await _req(
      'PATCH',
      '/auth/passkeys/${Uri.encodeComponent(id)}',
      body: {'name': name},
    ),
  );
  Future<void> deletePasskey(String id) =>
      _req('DELETE', '/auth/passkeys/${Uri.encodeComponent(id)}');
  Future<Json> passkeyLoginOptions({String? userName}) async => toJson(
    await _req(
      'POST',
      '/auth/passkeys/login/options',
      body: {if (userName != null && userName.isNotEmpty) 'userName': userName},
    ),
  );
  Future<Json> passkeyLoginVerify({
    required String challengeId,
    required String credentialId,
    required String clientDataJson,
    required String authenticatorData,
    required String signature,
  }) async => toJson(
    await _req(
      'POST',
      '/auth/passkeys/login/verify',
      body: {
        'challengeId': challengeId,
        'credentialId': credentialId,
        'clientDataJson': clientDataJson,
        'authenticatorData': authenticatorData,
        'signature': signature,
      },
    ),
  );

  // ------------------------------------------------------------ api tokens
  Future<List<Json>> apiTokens() async =>
      (await _req('GET', '/auth/tokens') as List).map(toJson).toList();
  Future<Json> createApiToken(
    String name, {
    List<String>? scopes,
    int? expiresInDays,
  }) async => toJson(
    await _req(
      'POST',
      '/auth/tokens',
      body: {
        'name': name,
        if (scopes != null && scopes.isNotEmpty) 'scopes': scopes,
        'expiresInDays': ?expiresInDays,
      },
    ),
  );
  Future<void> revokeApiToken(String id) => _req('DELETE', '/auth/tokens/$id');
  Future<void> revokeAllApiTokens() => _req('DELETE', '/auth/tokens/all');

  // ------------------------------------------------------------ operator
  Future<Json> selfBackupStatus() async =>
      toJson(await _req('GET', '/admin/self-backup'));
  Future<Json> runSelfBackup() async =>
      toJson(await _req('POST', '/admin/self-backup/run'));
  Future<Paged<Json>> auditPage({
    String? cursor,
    int limit = 100,
    String? user,
    String? method,
    String? path,
    int? status,
  }) async {
    final d = toJson(
      await _req(
        'GET',
        '/admin/audit',
        q: {
          'limit': limit,
          'before': cursor,
          'user': user,
          'method': method,
          'path': path,
          'status': status,
        },
      ),
    );
    final items = (d['items'] as List? ?? const []).map(toJson).toList();
    final next = d['nextBefore']?.toString();
    return Paged(items, next, next != null);
  }

  // --------------------------------------------------------------- users
  Future<UserAccount> me({CancelToken? cancelToken}) async =>
      UserAccount.fromJson(
        toJson(await _req('GET', '/users/me', cancelToken: cancelToken)),
      );
  Future<List<({String name, String description})>> scopes() async {
    final d = await _req('GET', '/users/scopes') as List;
    return d
        .map((e) => (name: '${e['name']}', description: '${e['description']}'))
        .toList();
  }

  Future<Paged<UserAccount>> users({
    String? search,
    String? scope,
    bool? locked,
    bool? mustChange,
    String? cursor,
    int limit = 50,
  }) async => Paged.from(
    await _req(
      'GET',
      '/users',
      q: _pg(cursor, limit, null, {
        'search': search,
        'scope': scope,
        'isLockedOut': locked,
        'mustChangePassword': mustChange,
      }),
    ),
    UserAccount.fromJson,
  );
  Future<UserAccount> user(String n) async =>
      UserAccount.fromJson(toJson(await _req('GET', '/users/${_e(n)}')));
  Future<Json> addUser(Json body) async =>
      toJson(await _req('POST', '/users', body: body));
  Future<UserAccount> patchUser(String n, Json body) async =>
      UserAccount.fromJson(
        toJson(await _req('PATCH', '/users/${_e(n)}', body: body)),
      );
  Future<void> deleteUser(String n) => _req('DELETE', '/users/${_e(n)}');
  Future<UserAccount> setScopes(String n, List<String> s) async =>
      UserAccount.fromJson(
        toJson(
          await _req('PUT', '/users/${_e(n)}/scopes', body: {'scopes': s}),
        ),
      );
  Future<void> lockUser(String n) => _req('POST', '/users/${_e(n)}/lock');
  Future<void> unlockUser(String n) => _req('POST', '/users/${_e(n)}/unlock');
  Future<Json> resetPassword(String n, {bool sendEmail = false}) async =>
      toJson(
        await _req(
          'POST',
          '/users/${_e(n)}/reset-password',
          q: {'sendEmail': sendEmail},
        ),
      );
  Future<void> revokeSessions(String n) =>
      _req('POST', '/users/${_e(n)}/revoke-sessions');

  // --------------------------------------------------------------- roots
  Future<Paged<Root>> roots({
    String? search,
    String? cursor,
    int limit = 50,
  }) async => Paged.from(
    await _req(
      'GET',
      '/roots',
      q: _pg(cursor, limit, null, {'search': search}),
    ),
    Root.fromJson,
  );
  Future<Root> root(String id) async =>
      Root.fromJson(toJson(await _req('GET', '/roots/$id')));
  Future<Root> createRoot(Json body) async =>
      Root.fromJson(toJson(await _req('POST', '/roots', body: body)));

  /// Personal local storage policy visible to the signed-in user (no server paths).
  Future<Json> personalRootOptions() async =>
      toJson(await _req('GET', '/roots/personal/options'));

  /// Creates a private local location under the administrator's personal storage policy.
  Future<Root> createPersonalRoot(Json body) async =>
      Root.fromJson(toJson(await _req('POST', '/roots/personal', body: body)));
  Future<Json> beginCloudOAuth(String provider, Json body) async => toJson(
    await _req('POST', '/roots/oauth/${_e(provider)}/authorize', body: body),
  );
  Future<Json> beginCloudReconnect(String provider, String rootId) async =>
      toJson(
        await _req(
          'POST',
          '/roots/oauth/${_e(provider)}/reconnect/${_e(rootId)}/authorize',
        ),
      );

  /// Effective provider availability and registration limits for this account.
  Future<Json> cloudOAuthOptions() async =>
      toJson(await _req('GET', '/roots/oauth/options'));

  /// Whether the browser has finished the authorization for this state.
  Future<Json> cloudOAuthStatus(String provider, String state) async => toJson(
    await _req(
      'GET',
      '/roots/oauth/${_e(provider)}/status',
      q: {'state': state},
    ),
  );

  /// [code] is optional: the browser callback now records it for the app.
  Future<Json> completeCloudOAuth(
    String provider,
    String state, [
    String? code,
  ]) async => toJson(
    await _req(
      'POST',
      '/roots/oauth/${_e(provider)}/complete',
      body: {'state': state, 'code': ?code},
    ),
  );
  Future<Json> resourceUsage() async =>
      toJson(await _req('GET', '/resources/usage'));

  /// Patches a root and keeps the response's warnings (for example, automatic share adjustments).
  Future<Json> patchRootRaw(String id, Json body) async =>
      toJson(await _req('PATCH', '/roots/$id', body: body));
  Future<Root> patchRoot(String id, Json body) async =>
      Root.fromJson(await patchRootRaw(id, body));
  Future<void> deleteRoot(String id) => _req('DELETE', '/roots/$id');
  Future<Json> browseLocal(String? path) async =>
      toJson(await _req('GET', '/roots/local/browse', q: {'path': path}));
  Future<Json> createLocalDirectory(String path, String name) async => toJson(
    await _req(
      'POST',
      '/roots/local/directories',
      body: {'path': path, 'name': name},
    ),
  );
  Future<List<Json>> shares(String id) async =>
      (await _req('GET', '/roots/$id/shares') as List).map(toJson).toList();
  Future<List<Json>> legacyShares(String id) async {
    try {
      return (await _req('GET', '/roots/$id/shares/legacy') as List)
          .map(toJson)
          .toList();
    } on ApiException catch (error) {
      if (error.isNotFound) return const [];
      rethrow;
    }
  }

  Future<List<Json>> setShares(String id, List<Json> s) async =>
      (await _req('PUT', '/roots/$id/shares', body: s) as List)
          .map(toJson)
          .toList();

  // -------------------------------------------------------- data / repos
  Future<Paged<Point>> datas({
    String? rootId,
    String? search,
    String? cursor,
    int limit = 100,
  }) async => Paged.from(
    await _req(
      'GET',
      '/datas',
      q: _pg(cursor, limit, null, {'rootId': rootId, 'search': search}),
    ),
    Point.fromJson,
  );
  Future<Point> data(String id) async =>
      Point.fromJson(toJson(await _req('GET', '/datas/$id')));
  Future<Point> createData(Json body) async =>
      Point.fromJson(toJson(await _req('POST', '/datas', body: body)));
  Future<bool> dataFolderEncryptionEnabled() async =>
      toBool(toJson(await _req('GET', '/datas/encryption/status'))['enabled']);
  Future<Point> unlockData(String id, String password) async => Point.fromJson(
    toJson(
      await _req(
        'POST',
        '/datas/${_e(id)}/unlock',
        body: {'password': password},
      ),
    ),
  );
  Future<Point> recoverData(String id, String recoveryKey) async =>
      Point.fromJson(
        toJson(
          await _req(
            'POST',
            '/datas/${_e(id)}/unlock/recovery',
            body: {'recoveryKey': recoveryKey},
          ),
        ),
      );
  Future<Point> rotateDataRecoveryKey(String id, String password) async =>
      Point.fromJson(
        toJson(
          await _req(
            'POST',
            '/datas/${_e(id)}/recovery-key/rotate',
            body: {'password': password},
          ),
        ),
      );
  Future<Point> changeDataPassword(
    String id,
    String currentPassword,
    String newPassword,
  ) async => Point.fromJson(
    toJson(
      await _req(
        'POST',
        '/datas/${_e(id)}/password/change',
        body: {'currentPassword': currentPassword, 'newPassword': newPassword},
      ),
    ),
  );
  Future<Point> lockData(String id) async =>
      Point.fromJson(toJson(await _req('POST', '/datas/${_e(id)}/lock')));
  Future<Point> patchData(String id, Json body) async =>
      Point.fromJson(toJson(await _req('PATCH', '/datas/$id', body: body)));
  Future<void> deleteData(
    String id, {
    bool confirmEncryptedKeyRemoval = false,
  }) => _req(
    'DELETE',
    '/datas/${_e(id)}',
    q: {if (confirmEncryptedKeyRemoval) 'confirmEncryptedKeyRemoval': true},
  );

  Future<Paged<Point>> repos({
    String? rootId,
    String? search,
    String? cursor,
    int limit = 100,
  }) async => Paged.from(
    await _req(
      'GET',
      '/repos',
      q: _pg(cursor, limit, null, {'rootId': rootId, 'search': search}),
    ),
    Point.fromJson,
  );
  Future<Point> repo(String id) async =>
      Point.fromJson(toJson(await _req('GET', '/repos/$id')));
  Future<Point> createRepo(Json body) async =>
      Point.fromJson(toJson(await _req('POST', '/repos', body: body)));
  Future<Point> patchRepo(String id, Json body) async =>
      Point.fromJson(toJson(await _req('PATCH', '/repos/$id', body: body)));
  Future<void> deleteRepo(String id) => _req('DELETE', '/repos/$id');
  Future<Point> changeRepoPassword(String id, String cur, String next) async =>
      Point.fromJson(
        toJson(
          await _req(
            'PUT',
            '/repos/$id/password',
            body: {'currentPassword': cur, 'newPassword': next},
          ),
        ),
      );
  Future<Paged<Snapshot>> snapshots(
    String id, {
    String? tag,
    String? path,
    bool? locked,
    String? idPrefix,
    String? cursor,
    int limit = 50,
  }) async => Paged.from(
    await _req(
      'GET',
      '/repos/$id/snapshots',
      q: _pg(cursor, limit, 'Desc', {
        'tag': tag,
        'path': path,
        'locked': locked,
        'idPrefix': idPrefix,
      }),
    ),
    Snapshot.fromJson,
  );

  Future<Paged<Node>> browseSnapshot(
    String id,
    String snap, {
    String? path,
    String? search,
    String? cursor,
    int limit = 100,
    String order = 'Asc',
  }) async => Paged.from(
    await _req(
      'GET',
      '/repos/$id/snapshots/${_e(snap)}/browse',
      q: _pg(cursor, limit, order, {'path': path, 'search': search}),
    ),
    Node.fromJson,
  );

  Future<Json> lockSnapshot(String id, String snap, bool lock) async => toJson(
    await _req(
      'POST',
      '/repos/$id/snapshots/${_e(snap)}/${lock ? 'lock' : 'unlock'}',
    ),
  );

  /// Finds the most recent job associated with a snapshot.
  /// Checks both the job's direct snapshot ID and its options for compatibility with older jobs.
  Future<RepoJob?> snapshotJob(String repoId, String snapshotId) async {
    String? cursor;
    do {
      final page = await jobs(
        repoId: repoId,
        cursor: cursor,
        limit: 100,
        order: 'Desc',
      );
      for (final job in page.items) {
        if (job.snapshotId == snapshotId ||
            job.options['snapshotId'] == snapshotId) {
          return job;
        }
      }
      cursor = page.hasMore ? page.nextCursor : null;
    } while (cursor != null);
    return null;
  }

  Future<RepoJob> backup(String repoId, Json body, {DateTime? runAt}) async =>
      RepoJob.fromJson(
        toJson(
          await _req(
            'POST',
            '/repos/$repoId/backup',
            body: body,
            q: {'runAt': runAt?.toUtc().toIso8601String()},
          ),
        ),
      );
  Future<RepoJob> restore(String repoId, Json body, {DateTime? runAt}) async =>
      RepoJob.fromJson(
        toJson(
          await _req(
            'POST',
            '/repos/$repoId/restore',
            body: body,
            q: {'runAt': runAt?.toUtc().toIso8601String()},
          ),
        ),
      );
  Future<RepoJob> check(String repoId, {DateTime? runAt}) async =>
      RepoJob.fromJson(
        toJson(
          await _req(
            'POST',
            '/repos/$repoId/check',
            q: {'runAt': runAt?.toUtc().toIso8601String()},
          ),
        ),
      );
  Future<RepoJob> forget(String repoId, List<String> snaps) async =>
      RepoJob.fromJson(
        toJson(
          await _req(
            'POST',
            '/repos/$repoId/forget',
            body: {'snapshots': snaps},
          ),
        ),
      );

  Future<RepoJob> retention(
    String repoId,
    Json policy, {
    bool dryRun = false,
  }) async => RepoJob.fromJson(
    toJson(
      await _req(
        'POST',
        '/repos/$repoId/retention',
        body: {'policy': policy, 'dryRun': dryRun},
      ),
    ),
  );

  // ----------------------------------------------------------- workflows
  Future<Paged<WorkflowDefinition>> workflows({
    String? cursor,
    int limit = 50,
  }) async => Paged.from(
    await _req('GET', '/workflows', q: _pg(cursor, limit, null)),
    WorkflowDefinition.fromJson,
  );

  Future<WorkflowDefinition> saveWorkflow(Json body, {String? id}) async =>
      WorkflowDefinition.fromJson(
        toJson(
          await _req(
            id == null ? 'POST' : 'PUT',
            id == null ? '/workflows' : '/workflows/$id',
            body: body,
          ),
        ),
      );

  Future<Json> previewWorkflow(Json body) async =>
      toJson(await _req('POST', '/workflows/preview', body: body));

  Future<void> deleteWorkflow(String id) => _req('DELETE', '/workflows/$id');

  Future<WorkflowRun> runWorkflow(String id) async =>
      WorkflowRun.fromJson(toJson(await _req('POST', '/workflows/$id/run')));

  Future<Paged<WorkflowRun>> workflowRuns({
    String? cursor,
    String? definitionId,
    int limit = 50,
  }) async => Paged.from(
    await _req(
      'GET',
      '/workflows/runs',
      q: _pg(cursor, limit, null, {'definitionId': definitionId}),
    ),
    WorkflowRun.fromJson,
  );

  Future<WorkflowRunDetail> workflowRun(String id) async =>
      WorkflowRunDetail.fromJson(
        toJson(await _req('GET', '/workflows/runs/$id')),
      );

  Future<void> acknowledgeWorkflowCopy(String runId, String taskId) => _req(
    'POST',
    '/workflows/runs/$runId/copies/${_e(taskId)}/acknowledge',
    body: {'confirmStopped': true},
  );

  Future<void> cancelWorkflowRun(String id) =>
      _req('POST', '/workflows/runs/$id/cancel');

  // ----------------------------------------------------------- schedules
  Future<Paged<Schedule>> schedules({
    String? repoId,
    bool? enabled,
    String? search,
    String? cursor,
    int limit = 50,
  }) async => Paged.from(
    await _req(
      'GET',
      '/schedules',
      q: _pg(cursor, limit, null, {
        'repoId': repoId,
        'enabled': enabled,
        'search': search,
      }),
    ),
    Schedule.fromJson,
  );
  Future<Schedule> createSchedule(Json body) async =>
      Schedule.fromJson(toJson(await _req('POST', '/schedules', body: body)));
  Future<Schedule> patchSchedule(String id, Json body) async =>
      Schedule.fromJson(
        toJson(await _req('PATCH', '/schedules/$id', body: body)),
      );
  Future<void> deleteSchedule(String id) => _req('DELETE', '/schedules/$id');
  Future<RepoJob> runSchedule(String id) async =>
      RepoJob.fromJson(toJson(await _req('POST', '/schedules/$id/run')));
  Future<List<DateTime>> previewCron(
    String cron, {
    String? tz,
    int count = 5,
  }) async {
    final d = toJson(
      await _req(
        'GET',
        '/schedules/preview',
        q: {'cron': cron, 'timeZone': tz, 'count': count},
      ),
    );
    return (d['occurrences'] as List? ?? [])
        .map((e) => toDate(e))
        .whereType<DateTime>()
        .toList();
  }

  Future<List<String>> previewCronLabels(
    String cron, {
    String? tz,
    int count = 5,
  }) async {
    final d = toJson(
      await _req(
        'GET',
        '/schedules/preview',
        q: {'cron': cron, 'timeZone': tz, 'count': count},
      ),
    );
    final labels = d['occurrenceLabels'] as List?;
    if (labels != null) return labels.map((e) => '$e').toList();
    return (d['occurrences'] as List? ?? []).map((e) => '$e').toList();
  }

  // ---------------------------------------------------------------- jobs
  /// [kind]: Backup|Restore|Check|Forget|Retention. [status]: Pending|Running|Succeeded|Failed|Cancelled.
  Future<Paged<RepoJob>> jobs({
    String? repoId,
    String? dataId,
    String? kind,
    String? status,
    String? cursor,
    int limit = 50,
    String order = 'Desc',
    bool admin = false,
    String? userName,
  }) async {
    final path = admin
        ? '/admin/jobs'
        : (repoId != null ? '/repos/$repoId/jobs' : '/jobs');
    final q = _pg(cursor, limit, order, {
      if (repoId != null && admin) 'repoId': repoId,
      'dataId': dataId,
      'kind': kind,
      'status': status,
      if (admin) 'userName': userName,
    });
    return Paged.from(await _req('GET', path, q: q), RepoJob.fromJson);
  }

  Future<RepoJob> job(String id, {bool admin = false}) async =>
      RepoJob.fromJson(
        toJson(await _req('GET', admin ? '/admin/jobs/$id' : '/jobs/$id')),
      );
  Future<void> deleteJob(String id) => _req('DELETE', '/jobs/$id');
  Future<void> cancelJob(String id, {bool admin = false}) =>
      _req('POST', admin ? '/admin/jobs/$id/cancel' : '/jobs/$id/cancel');
  Future<Paged<JobMessage>> jobMessages(
    String id, {
    String? search,
    String? cursor,
    int limit = 100,
    String order = 'Asc',
  }) async => Paged.from(
    await _req(
      'GET',
      '/jobs/$id/messages',
      q: _pg(cursor, limit, order, {'search': search}),
    ),
    JobMessage.fromJson,
  );

  // --------------------------------------------------------------- files
  Future<Paged<Node>> list(
    String pointId,
    String path, {
    String? search,
    String type = 'All',
    String? cursor,
    int limit = 100,
    String order = 'Asc',
  }) async => Paged.from(
    await _req(
      'GET',
      '/files/$pointId/list',
      q: _pg(cursor, limit, order, {
        'path': path,
        'search': search,
        'type': type == 'All' ? null : type,
      }),
    ),
    Node.fromJson,
  );
  Future<Node> metadata(String pointId, String path) async => Node.fromJson(
    toJson(await _req('GET', '/files/$pointId/metadata', q: {'path': path})),
  );
  Future<void> mkdir(String pointId, String path) =>
      _req('POST', '/files/$pointId/directories', body: {'path': path});
  Future<void> deleteEntry(String pointId, String path) =>
      _req('DELETE', '/files/$pointId/entry', q: {'path': path});
  Future<String> transfer(
    String src,
    String srcPath,
    String dst,
    String dstPath, {
    required bool copy,
  }) async {
    final d = toJson(
      await _req(
        'POST',
        '/files/transfer',
        body: {
          'sourcePointId': src,
          'sourcePath': srcPath,
          'destinationPointId': dst,
          'destinationPath': dstPath,
          'copy': copy,
        },
      ),
    );
    return '${d['jobId']}';
  }

  Future<Json> transferStatus(String jobId) async =>
      toJson(await _req('GET', '/files/transfers/${_e(jobId)}'));
  Future<void> cancelTransfer(String jobId) =>
      _req('POST', '/files/transfers/${_e(jobId)}/cancel');

  /// Polls a move/copy until finished. Returns an error string or null on success.
  /// Returns 'timeout' if it did not finish within [timeout] (the job continues server-side).
  /// Pass null for [timeout] to keep polling until completion or cancellation.
  Future<String?> awaitTransfer(
    String jobId, {
    Duration? timeout = const Duration(minutes: 3),
    void Function(int done, int total)? onProgress,
    bool Function()? shouldCancel,
  }) async {
    final end = timeout == null ? null : DateTime.now().add(timeout);
    final okRe = RegExp(r'(succe|complet|done|finish)', caseSensitive: false);
    final badRe = RegExp(r'(fail|error|cancel)', caseSensitive: false);
    var cancelSent = false;
    while (end == null || DateTime.now().isBefore(end)) {
      try {
        if (!cancelSent && shouldCancel?.call() == true) {
          await cancelTransfer(jobId);
          cancelSent = true;
        }
        final s = await transferStatus(jobId);
        final err = toStr(s['error']);
        if (err != null && err.isNotEmpty) {
          return cancelSent && err.toLowerCase().contains('cancel')
              ? 'cancelled'
              : err;
        }
        final st = '${s['state']}';
        final done = toInt(s['doneBytes']), total = toInt(s['totalBytes']);
        onProgress?.call(done, total);
        if (badRe.hasMatch(st)) {
          return cancelSent && st.toLowerCase().contains('cancel')
              ? 'cancelled'
              : 'Transfer $st';
        }
        if (okRe.hasMatch(st) || (total > 0 && done >= total)) return null;
      } on ApiException catch (e) {
        if (e.isNotFound && shouldCancel?.call() != true) {
          return 'Transfer status is no longer available. Refresh the folder to verify the result.';
        }
        rethrow;
      }
      await Future.delayed(const Duration(milliseconds: 800));
    }
    return 'timeout';
  }

  /// HEAD a file. Returns its size, or null if it does not exist.
  Future<int?> headSize(String pointId, String path) async {
    try {
      final r = await _d.head(
        '/files/$pointId/content',
        queryParameters: {'path': path},
        options: Options(validateStatus: (s) => s != null && s < 500),
      );
      if (r.statusCode == 200) {
        return int.tryParse(r.headers.value('content-length') ?? '');
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------ messages
  Future<Paged<Msg>> inbox({
    bool? unread,
    String? from,
    String? search,
    String? cursor,
    int limit = 50,
  }) async => Paged.from(
    await _req(
      'GET',
      '/messages/inbox',
      q: _pg(cursor, limit, 'Desc', {
        'unread': unread,
        'from': from,
        'search': search,
      }),
    ),
    Msg.fromJson,
  );
  Future<Paged<Msg>> sent({
    String? to,
    String? search,
    String? cursor,
    int limit = 50,
  }) async => Paged.from(
    await _req(
      'GET',
      '/messages/sent',
      q: _pg(cursor, limit, 'Desc', {'to': to, 'search': search}),
    ),
    Msg.fromJson,
  );
  Future<int> unreadCount() async =>
      toInt(toJson(await _req('GET', '/messages/unread-count'))['count']);
  Future<Msg> message(String id) async =>
      Msg.fromJson(toJson(await _req('GET', '/messages/$id')));
  Future<void> deleteMessage(String id) => _req('DELETE', '/messages/$id');
  Future<void> send(
    List<String> to,
    String subject,
    String body, {
    String? replyTo,
  }) => _req(
    'POST',
    '/messages',
    body: {
      'recipients': to,
      'subject': subject,
      'body': body,
      'replyToId': replyTo,
    },
  );
  Future<int> broadcast(String subject, String body) async => toInt(
    toJson(
      await _req(
        'POST',
        '/messages/broadcast',
        body: {'subject': subject, 'body': body},
      ),
    )['count'],
  );
  Future<void> markRead(String id, bool read) =>
      _req('POST', '/messages/$id/read', q: {'read': read});
  Future<int> readAll() async =>
      toInt(toJson(await _req('POST', '/messages/read-all'))['count']);

  // --------------------------------------------------------------- admin
  Future<Json> status() async => toJson(await _req('GET', '/admin/status'));
  Future<Paged<Json>> vfs({
    String? user,
    String? search,
    String? cursor,
    int limit = 100,
  }) async => Paged.from(
    await _req(
      'GET',
      '/admin/vfs',
      q: _pg(cursor, limit, null, {'user': user, 'search': search}),
    ),
    (j) => j,
  );
  Future<void> reloadVfs(String user) =>
      _req('POST', '/admin/vfs/users/${_e(user)}/reload');
  Future<void> resetQuota(String user, String pointId) => _req(
    'POST',
    '/admin/vfs/users/${_e(user)}/points/${_e(pointId)}/quota/reset',
  );
  Future<void> syncVfs() => _req('POST', '/admin/vfs/sync');
  Future<Paged<Json>> logs({
    String? search,
    String? minPriority,
    DateTime? from,
    DateTime? to,
    String? cursor,
    int limit = 100,
    String order = 'Desc',
  }) async => Paged.from(
    await _req(
      'GET',
      '/admin/logs',
      q: _pg(cursor, limit, order, {
        'search': search,
        'minPriority': minPriority,
        'from': from?.toUtc().toIso8601String(),
        'to': to?.toUtc().toIso8601String(),
      }),
    ),
    (j) => j,
  );
  Future<Paged<Json>> events({
    String? user,
    String? cursor,
    int limit = 100,
  }) async => Paged.from(
    await _req(
      'GET',
      '/admin/events',
      q: _pg(cursor, limit, 'Desc', {'user': user}),
    ),
    (j) => j,
  );
  Future<void> testEmail() => _req('POST', '/admin/email/test');

  Future<Json> notificationSettings() async =>
      toJson(await _req('GET', '/admin/settings/notifications'));
  Future<Json> saveNotificationSettings(Json body) async =>
      toJson(await _req('PUT', '/admin/settings/notifications', body: body));
  Future<Json> encryptionSettings() async =>
      toJson(await _req('GET', '/admin/settings/encryption'));
  Future<Json> saveEncryptionSettings(Json body) async =>
      toJson(await _req('PUT', '/admin/settings/encryption', body: body));
  Future<Json> startupSettings() async =>
      toJson(await _req('GET', '/admin/settings/startup'));
  Future<Json> saveStartupSettings(Json body) async =>
      toJson(await _req('PUT', '/admin/settings/startup', body: body));
  Future<Json> emailSettings() async =>
      toJson(await _req('GET', '/admin/settings/email'));
  Future<Json> saveEmailSettings(Json body) async =>
      toJson(await _req('PUT', '/admin/settings/email', body: body));
  Future<Json> rateLimitSettings() async =>
      toJson(await _req('GET', '/admin/settings/rate-limits'));
  Future<Json> saveRateLimitSettings(Json body) async =>
      toJson(await _req('PUT', '/admin/settings/rate-limits', body: body));
  Future<Json> operationalLimits() async =>
      toJson(await _req('GET', '/admin/settings/limits'));
  Future<Json> userResourceLimits(String userName) async =>
      toJson(await _req('GET', '/admin/settings/limits/users/${_e(userName)}'));
  Future<Json> saveUserResourceLimits(
    String userName,
    int? concurrency,
    int? pending,
    int? transfers,
    int? bandwidthBytesPerSecond,
  ) async => toJson(
    await _req(
      'PUT',
      '/admin/settings/limits/users/${_e(userName)}',
      body: {
        'maxConcurrentJobsPerUser': concurrency,
        'maxPendingJobsPerUser': pending,
        'maxConcurrentTransfersPerUser': transfers,
        'maxTransferBytesPerSecondPerUser': bandwidthBytesPerSecond,
      },
    ),
  );
  Future<void> clearUserResourceLimits(String userName) =>
      _req('DELETE', '/admin/settings/limits/users/${_e(userName)}');
  Future<List<Json>> adminResourceUsage() async =>
      (await _req('GET', '/admin/resources/usage') as List)
          .map(toJson)
          .toList();
  Future<Json> saveOperationalLimits(Json body) async =>
      toJson(await _req('PUT', '/admin/settings/limits', body: body));
  Future<Json> cloudRegistrationSettings() async =>
      toJson(await _req('GET', '/admin/settings/cloud-registration'));
  Future<Json> saveCloudRegistrationSettings(Json body) async => toJson(
    await _req('PUT', '/admin/settings/cloud-registration', body: body),
  );
  Future<Json> personalLocalStorageSettings() async =>
      toJson(await _req('GET', '/admin/settings/personal-local-storage'));
  Future<Json> savePersonalLocalStorageSettings(Json body) async => toJson(
    await _req('PUT', '/admin/settings/personal-local-storage', body: body),
  );
  Future<Json> qosSettings() async =>
      toJson(await _req('GET', '/admin/settings/qos'));
  Future<Json> saveQosSettings(Json body) async =>
      toJson(await _req('PUT', '/admin/settings/qos', body: body));
  Future<Json> adminOverview() async =>
      toJson(await _req('GET', '/admin/overview'));

  Future<Json> wolSettings() async =>
      toJson(await _req('GET', '/admin/settings/wol'));
  Future<Json> saveWolSettings(Json body) async =>
      toJson(await _req('PUT', '/admin/settings/wol', body: body));
  Future<Json> powerSettings() async =>
      toJson(await _req('GET', '/admin/settings/power'));
  Future<Json> savePowerSettings(Json body) async =>
      toJson(await _req('PUT', '/admin/settings/power', body: body));
  Future<Json> powerAgentStatus() async =>
      toJson(await _req('GET', '/power/agent/status'));
  Future<Json> requestPowerAction(String action) async =>
      toJson(await _req('POST', '/power/${_e(action.toLowerCase())}'));

  // --- search -------------------------------------------------------------
  Future<List<Json>> search(String q, {int limit = 50}) async =>
      (await _req('GET', '/search', q: {'q': q, 'limit': '$limit'}) as List)
          .map(toJson)
          .toList();

  // --- public share links --------------------------------------------------
  Future<Json> createShare({
    required String pointId,
    required String path,
    String? label,
    String? password,
    int? expiresInHours,
  }) async => await _req(
    'POST',
    '/shares',
    body: {
      'pointId': pointId,
      'path': path,
      'label': label,
      'password': password,
      'expiresInHours': expiresInHours,
    },
  );

  Future<List<Json>> listShares() async =>
      (await _req('GET', '/shares') as List).map(toJson).toList();

  Future<void> revokeShare(String id) async =>
      _req('DELETE', '/shares/${_e(id)}');
}
