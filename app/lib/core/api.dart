import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth.dart';
import 'config.dart';
import 'device.dart';

/// Error with a user-facing message extracted from the API response.
class ApiException implements Exception {
  final String message;
  final int? status;
  ApiException(this.message, [this.status]);

  @override
  String toString() => message;
}

String _extractDetail(dynamic data) {
  if (data is Map) {
    final d = data['detail'];
    if (d is String) return d;
    if (d is List && d.isNotEmpty) {
      final first = d.first;
      if (first is Map) return (first['msg'] ?? first['message'] ?? '参数有误').toString();
      return first.toString();
    }
    if (d is Map) return (d['message'] ?? d['msg'] ?? '请求失败').toString();
    final m = data['message'];
    if (m is String) return m;
  }
  return '';
}

/// Dio client bound to the auth state: adds the bearer token, refreshes it on 401, logs out when that fails.
Dio createApiClient(Ref ref) {
  final dio = Dio(
    BaseOptions(
      baseUrl: AppConfig.apiBase,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
      sendTimeout: const Duration(seconds: 60),
      headers: {'Accept': 'application/json'},
      validateStatus: (s) => s != null && s < 400,
    ),
  );
  final refreshDio = Dio(BaseOptions(baseUrl: AppConfig.apiBase));
  bool refreshing = false;

  Future<bool> refresh() async {
    final auth = ref.read(authControllerProvider.notifier);
    final refreshToken = auth.refreshToken;
    if (refreshToken == null || refreshToken.isEmpty) return false;
    if (refreshing) return false;
    refreshing = true;
    try {
      final r = await refreshDio.post('/api/auth/refresh', data: {'refresh': refreshToken});
      final j = r.data as Map<String, dynamic>;
      await auth.setTokens(j['access_token'] as String, j['refresh_token'] as String, user: j['user']);
      return true;
    } catch (_) {
      return false;
    } finally {
      refreshing = false;
    }
  }

  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        final token = ref.read(authControllerProvider).accessToken;
        if (token != null && token.isNotEmpty) {
          options.headers['Authorization'] = 'Bearer $token';
        }
        // the device whitelist (DESIGN.md §13): every call names this installation
        options.headers.addAll(Device.info?.headers ?? const <String, String>{});
        handler.next(options);
      },
      onError: (e, handler) async {
        final response = e.response;
        final path = e.requestOptions.path;
        final sentAuth = e.requestOptions.headers['Authorization']?.toString();
        final isAuthCall = path.contains('/api/auth/login') || path.contains('/api/auth/refresh') || path.contains('/api/auth/register');
        // the server refused this device (not approved / unbound): the router shows the device page
        final blocked = response?.statusCode == 403 ? deviceErrorOf(response?.data) : null;
        if (blocked != null && !isAuthCall && ref.read(authControllerProvider).isLoggedIn) {
          ref.read(deviceStateProvider.notifier).blocked(blocked, _extractDetail(response?.data));
        }
        if (response?.statusCode == 401 && !isAuthCall) {
          final current = 'Bearer ${ref.read(authControllerProvider).accessToken ?? ''}';
          // Only react if this request carried the token we still hold; stale/anonymous
          // requests (e.g. fired before login) must not log the user out.
          if (sentAuth == null || sentAuth != current) {
            return handler.next(e);
          }
          final opts = e.requestOptions;
          final retried = opts.extra['__retried'] == true;
          if (!retried && await refresh()) {
            opts.extra['__retried'] = true;
            try {
              final r = await dio.fetch(opts);
              return handler.resolve(r);
            } on DioException catch (e2) {
              return handler.next(e2);
            }
          }
          await ref.read(authControllerProvider.notifier).logout(silent: true);
        }
        handler.next(e);
      },
    ),
  );
  return dio;
}

/// Turns a DioException into an ApiException with a readable message; other errors pass through.
Never throwApi(DioException e) {
  final detail = _extractDetail(e.response?.data);
  if (e.response?.statusCode == 401) {
    throw ApiException(detail.isEmpty ? '登录已过期，请重新登录' : detail, 401);
  }
  if (e.type == DioExceptionType.connectionTimeout || e.type == DioExceptionType.receiveTimeout || e.type == DioExceptionType.sendTimeout) {
    throw ApiException('网络连接超时，请检查网络后重试', null);
  }
  if (e.type == DioExceptionType.connectionError) {
    throw ApiException('无法连接服务器，请检查网络', null);
  }
  if (e.response?.statusCode == 413) throw ApiException('文件太大了', 413);
  if (e.response?.statusCode == 403) throw ApiException(detail.isEmpty ? '没有权限执行这个操作' : detail, 403);
  throw ApiException(detail.isEmpty ? '请求失败（${e.response?.statusCode ?? '网络错误'}），请稍后重试' : detail, e.response?.statusCode);
}

String errorMessage(Object e) {
  if (e is ApiException) return e.message;
  if (e is DioException) {
    try {
      throwApi(e);
    } on ApiException catch (a) {
      return a.message;
    }
  }
  return '出错了：$e';
}

/// The Dio client (bearer token, refresh on 401). Defined here so the cache layer can use it without a cycle.
final apiClientProvider = Provider<Dio>((ref) => createApiClient(ref));
