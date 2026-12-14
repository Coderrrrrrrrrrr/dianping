import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'models.dart';
import 'providers.dart';

class AuthState {
  final User? user;
  final String? accessToken;
  final String? refreshToken;
  final bool initialized;

  const AuthState({this.user, this.accessToken, this.refreshToken, this.initialized = false});

  bool get isLoggedIn => accessToken != null && accessToken!.isNotEmpty && user != null;

  static const empty = AuthState();
}

class AuthController extends Notifier<AuthState> {
  static const _storage = FlutterSecureStorage();
  static const _kAccess = 'xz_access_token';
  static const _kRefresh = 'xz_refresh_token';
  static const _kUser = 'xz_user_json';

  @override
  AuthState build() {
    _restore();
    return const AuthState();
  }

  String? get refreshToken => state.refreshToken;
  String? get accessToken => state.accessToken;

  Future<void> _restore() async {
    try {
      final access = await _storage.read(key: _kAccess);
      final refresh = await _storage.read(key: _kRefresh);
      final prefs = await SharedPreferences.getInstance();
      final userJson = prefs.getString(_kUser);
      User? user;
      if (userJson != null) {
        try {
          user = User.fromJson(jsonDecode(userJson) as Map<String, dynamic>);
        } catch (_) {}
      }
      state = AuthState(user: user, accessToken: access, refreshToken: refresh, initialized: true);
    } catch (_) {
      state = const AuthState(initialized: true);
    }
  }

  Future<void> setTokens(String access, String refresh, {User? user}) async {
    await _storage.write(key: _kAccess, value: access);
    await _storage.write(key: _kRefresh, value: refresh);
    if (user != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kUser, jsonEncode(user.toJson()));
    }
    state = AuthState(user: user ?? state.user, accessToken: access, refreshToken: refresh, initialized: true);
  }

  Future<void> setUser(User user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kUser, jsonEncode(user.toJson()));
    state = AuthState(user: user, accessToken: state.accessToken, refreshToken: state.refreshToken, initialized: true);
  }

  Future<void> logout({bool silent = false}) async {
    if (!silent) {
      final refresh = state.refreshToken;
      if (refresh != null && refresh.isNotEmpty) {
        try {
          await Dio(BaseOptions(baseUrl: AppConfig.apiBase)).post('/api/auth/logout', data: {'refresh': refresh});
        } catch (_) {}
      }
    }
    await _storage.delete(key: _kAccess);
    await _storage.delete(key: _kRefresh);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kUser);
    state = const AuthState(initialized: true);
  }

  Future<User> refreshProfile() async {
    final r = await ref.read(apiClientProvider).get('/api/auth/me');
    final user = User.fromJson(r.data as Map<String, dynamic>);
    await setUser(user);
    return user;
  }
}

final authControllerProvider = NotifierProvider<AuthController, AuthState>(AuthController.new);

/// Id of the signed-in account (null while logged out); the local cache is stored per account.
final authUserIdProvider = Provider<int?>((ref) => ref.watch(authControllerProvider.select((s) => s.user?.id)));
