import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/auth_storage.dart';
import '../services/offline_queue_service.dart';

final authStorageProvider = Provider<AuthStorage>((ref) => AuthStorage());
final offlineQueueServiceProvider = Provider<OfflineQueueService>((ref) => OfflineQueueService());

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(ref.watch(authStorageProvider), ref.watch(offlineQueueServiceProvider));
});

class ThemeModeNotifier extends StateNotifier<ThemeMode> {
  final AuthStorage _storage;

  ThemeModeNotifier(this._storage) : super(ThemeMode.system) {
    _load();
  }

  Future<void> _load() async {
    final saved = await _storage.getThemeMode();
    if (saved == 'light') {
      state = ThemeMode.light;
    } else if (saved == 'dark') {
      state = ThemeMode.dark;
    } else {
      state = ThemeMode.system;
    }
  }

  Future<void> setMode(ThemeMode mode) async {
    state = mode;
    final raw = mode == ThemeMode.light ? 'light' : (mode == ThemeMode.dark ? 'dark' : 'system');
    await _storage.setThemeMode(raw);
  }
}

final themeModeProvider = StateNotifierProvider<ThemeModeNotifier, ThemeMode>((ref) {
  return ThemeModeNotifier(ref.watch(authStorageProvider));
});

class AuthState {
  final bool initializing;
  final bool busy;
  final AppUser? user;
  final String? error;

  const AuthState({
    this.initializing = true,
    this.busy = false,
    this.user,
    this.error,
  });

  AuthState copyWith({
    bool? initializing,
    bool? busy,
    AppUser? user,
    bool clearUser = false,
    String? error,
    bool clearError = false,
  }) {
    return AuthState(
      initializing: initializing ?? this.initializing,
      busy: busy ?? this.busy,
      user: clearUser ? null : (user ?? this.user),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class AuthNotifier extends StateNotifier<AuthState> {
  final AuthStorage _storage;
  final ApiClient _api;

  AuthNotifier(this._storage, this._api) : super(const AuthState()) {
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    final token = await _storage.getToken();
    final cachedUser = await _storage.getUser();
    if (token == null || token.isEmpty || cachedUser == null) {
      state = state.copyWith(initializing: false, clearUser: true);
      return;
    }

    state = state.copyWith(initializing: false, user: cachedUser);

    // Refresh user silently; only log out on explicit 401
    try {
      final freshUser = await _api.fetchMe();
      await _storage.saveSession(token: token, user: freshUser);
      state = state.copyWith(user: freshUser);
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        await _storage.clearSession();
        state = state.copyWith(clearUser: true);
      }
    } catch (_) {
      // Keep cached session if offline
    }
  }

  Future<bool> login(String email, String password) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      final res = await _api.login(email: email, password: password);
      await _storage.saveSession(token: res.token, user: res.user);
      state = state.copyWith(busy: false, user: res.user);
      return true;
    } catch (e) {
      state = state.copyWith(busy: false, error: e.toString());
      return false;
    }
  }

  Future<String?> sendSignupOtp(String name, String email) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      final msg = await _api.sendSignupOtp(name: name, email: email);
      state = state.copyWith(busy: false);
      return msg;
    } catch (e) {
      state = state.copyWith(busy: false, error: e.toString());
      return null;
    }
  }

  Future<bool> register(
    String name,
    String email,
    String password,
    String otp, {
    String? upiId,
    String? whatsappPhone,
  }) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      final res = await _api.register(
        name: name,
        email: email,
        password: password,
        otp: otp,
        upiId: upiId,
        whatsappPhone: whatsappPhone,
      );
      await _storage.saveSession(token: res.token, user: res.user);
      state = state.copyWith(busy: false, user: res.user);
      return true;
    } catch (e) {
      state = state.copyWith(busy: false, error: e.toString());
      return false;
    }
  }

  Future<void> updateProfile({
    required String name,
    String? avatarData,
    bool updateAvatar = false,
    String? upiId,
    bool updateUpi = false,
    String? whatsappPhone,
    bool updateWhatsapp = false,
  }) async {
    final token = await _storage.getToken();
    final updatedUser = await _api.updateProfile(
      name: name,
      avatarData: avatarData,
      updateAvatar: updateAvatar,
      upiId: upiId,
      updateUpi: updateUpi,
      whatsappPhone: whatsappPhone,
      updateWhatsapp: updateWhatsapp,
    );
    if (token != null && token.isNotEmpty) {
      await _storage.saveSession(token: token, user: updatedUser);
    }
    state = state.copyWith(user: updatedUser);
  }

  Future<bool> loginWithGoogle() async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      const webClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID', defaultValue: '');
      final google = GoogleSignIn(
        scopes: const ['email', 'profile'],
        serverClientId: webClientId.isNotEmpty ? webClientId : null,
      );
      final account = await google.signIn();
      if (account == null) {
        state = state.copyWith(busy: false);
        return false;
      }
      final auth = await account.authentication;
      final idToken = auth.idToken;
      if (idToken == null || idToken.isEmpty) {
        state = state.copyWith(
          busy: false,
          error:
              'Google Sign-In needs GOOGLE_WEB_CLIENT_ID & keystore SHA-1 configured in Google Cloud Console. Use Email Code or Password meanwhile.',
        );
        return false;
      }
      final res = await _api.googleSignIn(idToken: idToken);
      await _storage.saveSession(token: res.token, user: res.user);
      state = state.copyWith(busy: false, user: res.user);
      return true;
    } catch (e) {
      state = state.copyWith(
        busy: false,
        error: 'Google Sign-In unavailable ($e). Try Email Code or Password below.',
      );
      return false;
    }
  }

  Future<String?> sendEmailLoginOtp(String email, {String? name}) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      final msg = await _api.sendEmailLoginOtp(email: email, name: name);
      state = state.copyWith(busy: false);
      return msg;
    } catch (e) {
      state = state.copyWith(busy: false, error: e.toString());
      return null;
    }
  }

  Future<bool> verifyEmailLoginOtp({
    required String email,
    required String otp,
    String? name,
  }) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      final res = await _api.verifyEmailLoginOtp(email: email, otp: otp, name: name);
      await _storage.saveSession(token: res.token, user: res.user);
      state = state.copyWith(busy: false, user: res.user);
      return true;
    } catch (e) {
      state = state.copyWith(busy: false, error: e.toString());
      return false;
    }
  }

  Future<void> logout() async {
    await GoogleSignIn().signOut().catchError((_) => null);
    await _storage.clearSession();
    await _api.offlineCache.clearAllCaches();
    state = const AuthState(initializing: false);
  }

  Future<void> deleteAccount() async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      await _api.deleteAccount();
      await _storage.clearSession();
      await _api.offlineCache.clearAllCaches();
      state = const AuthState(initializing: false);
    } catch (e) {
      state = state.copyWith(busy: false, error: e.toString());
      rethrow;
    }
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }
}

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  return AuthNotifier(ref.watch(authStorageProvider), ref.watch(apiClientProvider));
});

final groupsProvider = FutureProvider<List<GroupSummary>>((ref) async {
  final user = ref.watch(authProvider).user;
  if (user == null) return [];
  return ref.watch(apiClientProvider).fetchGroups();
});

final summaryProvider = FutureProvider<OverallSummary?>((ref) async {
  final user = ref.watch(authProvider).user;
  if (user == null) return null;
  return ref.watch(apiClientProvider).fetchSummary();
});

final groupDetailProvider = FutureProvider.family<GroupDetail, String>((ref, groupId) async {
  return ref.watch(apiClientProvider).fetchGroupDetail(groupId);
});

final offlineQueueProvider = FutureProvider<List<QueuedExpenseMutation>>((ref) async {
  final user = ref.watch(authProvider).user;
  if (user == null) return [];
  return ref.watch(offlineQueueServiceProvider).getQueue();
});

final pendingExpensesProvider =
    FutureProvider.family<List<QueuedExpenseMutation>, String>((ref, groupId) async {
  final all = await ref.watch(offlineQueueProvider.future);
  return all.where((e) => e.groupId == groupId).toList();
});

Future<({int synced, int failed})> syncOfflineQueueAndRefresh(WidgetRef ref) async {
  final queueSvc = ref.read(offlineQueueServiceProvider);
  final api = ref.read(apiClientProvider);
  final res = await queueSvc.flushQueue(api);
  ref.invalidate(offlineQueueProvider);
  if (res.synced > 0) {
    ref.invalidate(groupsProvider);
    ref.invalidate(summaryProvider);
    ref.invalidate(groupDetailProvider);
  }
  return res;
}
