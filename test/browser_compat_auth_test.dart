import 'package:dio/dio.dart';
import 'package:evergreen/core/config/environment_config.dart';
import 'package:evergreen/core/errors/failures.dart';
import 'package:evergreen/core/network/api_client.dart';
import 'package:evergreen/core/network/interceptors/auth_interceptor.dart';
import 'package:evergreen/core/storage/token_storage.dart';
import 'package:evergreen/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:evergreen/features/landing/presentation/widgets/web_login_popup.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ThrowingSecureStorage extends FlutterSecureStorage {
  const _ThrowingSecureStorage();

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    throw UnsupportedError('WebCrypto SubtleCrypto unavailable');
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    throw UnsupportedError('WebCrypto SubtleCrypto unavailable');
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    throw UnsupportedError('WebCrypto SubtleCrypto unavailable');
  }
}

class _StubAuthApi implements ApiClient {
  @override
  Future<Either<Failure, T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    T Function(dynamic data)? parser,
  }) async {
    return right({
      'access_token': 'jwt-browser-test-123',
      'data': {
        'id': 42,
        'name': 'Browser Tester',
        'email': 'tester@evergreen.com',
        'phone': '9876543210',
        'designation': 'Super Admin',
        'is_active': true,
      },
      'permissions': ['view_dashboard'],
      'roles': [
        {'id': 1, 'name': 'super_admin'},
      ],
    } as T);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubFailingTokenStorage extends TokenStorage {
  @override
  Future<String?> getAccessToken() async => throw StateError('storage locked');
}

void main() {
  setUpAll(() => EnvironmentConfig.initialize(Environment.dev));

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('TokenStorage falls back cleanly when FlutterSecureStorage throws',
      () async {
    final storage = TokenStorage(storage: const _ThrowingSecureStorage());

    final deviceId = await storage.getDeviceId();
    expect(deviceId.length, 32);

    await storage.saveAccessToken('tok-abc');
    await storage.saveSessionUser({'id': '1', 'name': 'Test'});
    await storage.savePermissions(['a', 'b']);
    await storage.saveRoles([
      {'id': 1},
    ]);

    expect(await storage.getAccessToken(), 'tok-abc');
    expect(await storage.hasValidTokens(), isTrue);
    expect((await storage.getSessionUser())?['name'], 'Test');
    expect(await storage.getPermissions(), ['a', 'b']);
    expect((await storage.getRoles()).length, 1);

    // Also verifies SharedPreferences fallback survives a fresh TokenStorage instance.
    final fresh = TokenStorage(storage: const _ThrowingSecureStorage());
    expect(await fresh.getAccessToken(), 'tok-abc');
    expect((await fresh.getSessionUser())?['name'], 'Test');
    expect(await fresh.getDeviceId(), deviceId);

    await fresh.clearAll();
    expect(await fresh.getAccessToken(), isNull);
    expect(await fresh.hasValidTokens(), isFalse);
  });

  test('AuthRepositoryImpl.login succeeds when WebCrypto secure storage throws',
      () async {
    final storage = TokenStorage(storage: const _ThrowingSecureStorage());
    final repo = AuthRepositoryImpl(_StubAuthApi(), storage);

    final result = await repo.login(
      email: '9876543210',
      password: 'Password@1',
    );

    expect(result.isRight(), isTrue);
    final auth = result.getOrElse((_) => throw StateError('expected Right'));
    expect(auth.tokens.accessToken, 'jwt-browser-test-123');
    expect(auth.user.name, 'Browser Tester');
    expect(await storage.getAccessToken(), 'jwt-browser-test-123');
  });

  test('AuthInterceptor forwards request even if token lookup throws',
      () async {
    final container = ProviderContainer(
      overrides: [
        tokenStorageProvider.overrideWithValue(_StubFailingTokenStorage()),
      ],
    );
    addTearDown(container.dispose);

    late AuthInterceptor interceptor;
    container.read(
      Provider((ref) {
        interceptor = AuthInterceptor(ref);
        return interceptor;
      }),
    );

    var forwarded = false;
    final handler = _RecordingRequestHandler(() => forwarded = true);
    interceptor.onRequest(RequestOptions(path: 'user/getProfile'), handler);
    await Future<void>.delayed(Duration.zero);

    expect(forwarded, isTrue);
  });

  testWidgets('WebLoginPopup renders cleanly on mobile, tablet, and desktop browsers',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    for (final size in const [
      Size(375, 667),
      Size(768, 1024),
      Size(1280, 800),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tokenStorageProvider.overrideWithValue(
              TokenStorage(storage: const _ThrowingSecureStorage()),
            ),
            authStateProvider.overrideWith((ref) => _IdleAuthNotifier(ref)),
          ],
          child: const MaterialApp(
            home: Scaffold(body: WebLoginPopup()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull, reason: 'size=$size');
      expect(find.text('Welcome Back'), findsOneWidget, reason: 'size=$size');
      expect(find.text('Sign In'), findsOneWidget, reason: 'size=$size');
    }
  });
}

class _IdleAuthNotifier extends AuthStateNotifier {
  _IdleAuthNotifier(super.ref);
}

class _RecordingRequestHandler extends RequestInterceptorHandler {
  _RecordingRequestHandler(this.onNext);
  final VoidCallback onNext;

  @override
  void next(RequestOptions requestOptions) {
    onNext();
  }
}
