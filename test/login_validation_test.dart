import 'package:dio/dio.dart';
import 'package:evergreen/core/errors/error_handler.dart';
import 'package:evergreen/core/errors/failures.dart';
import 'package:evergreen/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/auth/domain/repositories/auth_repository.dart';
import 'package:evergreen/features/auth/presentation/screens/login_screen.dart';
import 'package:evergreen/features/landing/presentation/widgets/web_login_popup.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';

class _FailingAuthRepository extends Fake implements AuthRepository {
  _FailingAuthRepository(this.failure);

  Failure failure;

  @override
  Future<bool> isAuthenticated() async => false;

  @override
  Future<Either<Failure, User>> getCurrentUser() async => Left(failure);

  @override
  Future<Either<Failure, AuthResponse>> login({
    required String email,
    required String password,
  }) async =>
      Left(failure);

  @override
  Future<Either<Failure, AuthResponse>> register({
    required String email,
    required String password,
    required String name,
  }) async =>
      Left(failure);

  @override
  Future<Either<Failure, Unit>> logout() async => const Right(unit);
}

void main() {
  test('ErrorHandler preserves server message on 404 and msg key', () {
    final dio = DioException(
      requestOptions: RequestOptions(path: 'auth/signIn'),
      type: DioExceptionType.badResponse,
      response: Response(
        requestOptions: RequestOptions(path: 'auth/signIn'),
        statusCode: 404,
        data: {'message': 'User not found'},
      ),
    );
    expect(ErrorHandler.handleException(dio).displayMessage, 'User not found');

    final msgKey = DioException(
      requestOptions: RequestOptions(path: 'auth/signIn'),
      type: DioExceptionType.badResponse,
      response: Response(
        requestOptions: RequestOptions(path: 'auth/signIn'),
        statusCode: 401,
        data: {'msg': 'Invalid password'},
      ),
    );
    expect(
      ErrorHandler.handleException(msgKey).displayMessage,
      'Invalid password',
    );
  });

  testWidgets(
      'Mobile LoginScreen shows field validators and inline wrong credentials error',
      (tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repo = _FailingAuthRepository(
      const AuthenticationFailure(message: 'Invalid mobile number or password'),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(home: LoginScreen()),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> tapSignIn() async {
      final btn = find.text('Sign In');
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pumpAndSettle();
    }

    // Empty submit triggers required validators cleanly without clipping.
    await tapSignIn();
    expect(find.text('Mobile number is required'), findsOneWidget);
    expect(find.text('Password is required'), findsOneWidget);

    // Short mobile number shows 10-digit validation message.
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Mobile Number'),
      '12345',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'wrongpass',
    );
    await tapSignIn();
    expect(find.text('Mobile number must be 10 digits'), findsOneWidget);

    // Valid-format wrong mobile / password surfaces inline banner inside form.
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Mobile Number'),
      '9876543210',
    );
    await tapSignIn();

    expect(find.byKey(const ValueKey('login-error-banner')), findsOneWidget);
    expect(find.text('Invalid mobile number or password'), findsOneWidget);

    // Editing either field clears the stale login error banner.
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'anotherpass',
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('login-error-banner')), findsNothing);
  });

  testWidgets(
      'WebLoginPopup shows field validators and inline error inside the dialog',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repo = _FailingAuthRepository(
      const AuthenticationFailure(message: 'Invalid mobile number or password'),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(
          home: Scaffold(body: WebLoginPopup()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();
    expect(find.text('Mobile number is required'), findsOneWidget);
    expect(find.text('Password is required'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Mobile Number'),
      '9876543210',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'wrongpass',
    );
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('web-login-error-banner')), findsOneWidget);
    expect(find.text('Invalid mobile number or password'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'newpass',
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('web-login-error-banner')), findsNothing);
  });
}
