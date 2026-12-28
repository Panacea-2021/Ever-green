import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/features/amcs/data/amc_provider.dart';
import 'package:evergreen/features/amcs/presentation/screens/create_amc_screen.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/shared/widgets/global_scroll_to_top.dart';
import 'package:evergreen/web/widgets/web_success_toast.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

const _createdCompany = Company(
  id: 99,
  name: 'New Test Company',
  branchName: 'Hyderabad',
  email: 'test@example.com',
  serviceType: CompanyServiceType.regular,
);

/// Minimal [AmcRepository] stand-in so the create call succeeds without a
/// backend. Only [createCompany] is exercised by this flow.
class _FakeAmcRepository implements AmcRepository {
  _FakeAmcRepository({this.error});

  final Object? error;
  int createCalls = 0;

  @override
  Future<({Company? company, bool emailSent})> createCompany(
    CompanyInput input, {
    bool omitEmptyOptionals = false,
  }) async {
    createCalls++;
    if (error != null) throw error!;
    return (company: _createdCompany, emailSent: false);
  }

  @override
  Future<({Company? company, bool emailSent})> updateCompany(
    int id,
    CompanyInput input,
  ) async {
    return (company: _createdCompany, emailSent: false);
  }

  @override
  Future<Company?> renewCompany(
    Company company, {
    required DateTime startDate,
    required DateTime endDate,
    AmcType? amcType,
  }) async =>
      null;

  @override
  Future<void> setCompanyActive(int id, {required bool isActive}) async {}

  @override
  Future<void> rejectTask(int taskId, String reason) async {}

  @override
  Future<String> uploadLogo(XFile file) async => '';

  @override
  Future<CompanyUploadResult> uploadCompanyData({
    String? path,
    List<int>? bytes,
    required String fileName,
  }) async =>
      const CompanyUploadResult(
        message: '',
        added: 0,
        skipped: 0,
        errors: [],
      );
}

class _ListPage extends StatelessWidget {
  const _ListPage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: () => context.push('/create'),
          child: const Text('LIST PAGE'),
        ),
      ),
    );
  }
}

Widget _app(GoRouter router, _FakeAmcRepository repo) {
  return ProviderScope(
    overrides: [
      currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
      companiesProvider.overrideWith((ref) async => const <Company>[]),
      amcRepositoryProvider.overrideWithValue(repo),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      // Mirrors lib/app.dart: the toast host sits above the router on both
      // website and mobile.
      builder: (context, child) => WebSuccessToastHost(
        child: kIsWeb
            ? GlobalScrollToTop(
                child: child ?? const SizedBox.shrink(),
              )
            : child ?? const SizedBox.shrink(),
      ),
    ),
  );
}

Future<GoRouter> _pumpList(WidgetTester tester, _FakeAmcRepository repo) async {
  final router = GoRouter(
    initialLocation: '/list',
    routes: [
      GoRoute(path: '/list', builder: (_, __) => const _ListPage()),
      GoRoute(path: '/create', builder: (_, __) => const CreateAmcScreen()),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(_app(router, repo));
  await tester.pumpAndSettle();
  return router;
}

Future<void> _openCreate(WidgetTester tester) async {
  await tester.tap(find.text('LIST PAGE'));
  // The form has text fields, whose cursor blink never lets pumpAndSettle
  // finish, so advance a few frames instead.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _fillRequiredFields(WidgetTester tester) async {
  final fields = find.byType(TextField);
  // Company name, company email, GST, address, manager name,
  // manager mobile, manager email, manager password (Branch uses picker).
  expect(fields, findsWidgets);
  await tester.enterText(fields.at(0), 'New Test Company');
  final branchPicker = find.byKey(const Key('companyBranchDropdown'));
  await tester.ensureVisible(branchPicker);
  await tester.tap(branchPicker);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Hyderabad').last);
  await tester.pumpAndSettle();
  await tester.enterText(fields.at(2), '29ABCDE1234F1Z5');
  await tester.enterText(fields.at(3), 'Hitech City, Hyderabad');
  await tester.enterText(fields.at(4), 'Priya');
  await tester.enterText(fields.at(5), '9876543210');
  await tester.enterText(fields.at(6), 'priya@newtest.com');
  await tester.pump();
}

void main() {
  // Runs on both mobile (VM, !kIsWeb) and website (`flutter test --platform chrome`).
  testWidgets(
    'company create shows the global success toast after the page pops',
    (tester) async {
      final repo = _FakeAmcRepository();
      await _pumpList(tester, repo);
      await _openCreate(tester);

      expect(find.text('Create'), findsOneWidget);
      await _fillRequiredFields(tester);

      await tester.tap(find.text('Create'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      // The create route is gone and the list is visible again...
      expect(repo.createCalls, 1);
      expect(find.text('LIST PAGE'), findsOneWidget);
      expect(find.byType(CreateAmcScreen), findsNothing);
      // ...and the success message is still on screen above the list.
      // Credentials were requested and the fake reports the email was not
      // sent, so the toast may also mention that.
      expect(find.textContaining('Company created successfully.'), findsOneWidget);

      // It auto-dismisses.
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('Company created successfully.'), findsNothing);
    },
  );

  testWidgets(
    'company create failure shows the error and stays on the page',
    (tester) async {
      final repo = _FakeAmcRepository(error: Exception('Backend rejected'));
      await _pumpList(tester, repo);
      await _openCreate(tester);
      await _fillRequiredFields(tester);

      await tester.tap(find.text('Create'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(repo.createCalls, 1);
      expect(find.textContaining('Company created successfully.'), findsNothing);
      expect(find.textContaining('Backend rejected'), findsOneWidget);
      // A failed create keeps the form open so the user can retry.
      expect(find.byType(CreateAmcScreen), findsOneWidget);
    },
  );
}
