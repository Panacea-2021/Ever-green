import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/features/amcs/presentation/screens/create_amc_screen.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:evergreen/web/widgets/web_header_actions.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _company = Company(
  id: 47,
  name: 'Kishore Industries',
  branchName: 'Hyderabad',
  email: 'kishore@gmail.com',
  serviceType: CompanyServiceType.regular,
);

List<Override> _overrides() => [
      currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
      companiesProvider.overrideWith((ref) async => const [_company]),
    ];

Widget _screen({Map<String, dynamic>? edit}) {
  return ProviderScope(
    overrides: _overrides(),
    child: MaterialApp(home: CreateAmcScreen(editCompany: edit)),
  );
}

void main() {
  // The website layout and its header actions only exist when kIsWeb is true,
  // so these run under `flutter test --platform chrome`.
  testWidgets(
    'create mode keeps the Create label',
    (tester) async {
      await tester.pumpWidget(_screen());
      await tester.pump();

      expect(find.text('Create'), findsOneWidget);
      expect(find.text('Update'), findsNothing);
    },
    skip: !kIsWeb,
  );

  testWidgets(
    'edit mode shows the Update label',
    (tester) async {
      await tester.pumpWidget(_screen(edit: const {'companyId': 47}));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Update'), findsOneWidget);
      expect(find.text('Create'), findsNothing);
    },
    skip: !kIsWeb,
  );

  testWidgets(
    'create page header keeps Bulk Upload but drops Add',
    (tester) async {
      final container = ProviderContainer(overrides: _overrides());
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: CreateAmcScreen()),
        ),
      );
      await tester.pump();
      await tester.pump();

      final labels = container
          .read(webHeaderActionsProvider)
          .actions
          .map((action) => action.label)
          .toList();

      expect(labels, contains('Bulk Upload'));
      expect(labels, isNot(contains('Add')));
    },
    skip: !kIsWeb,
  );
}
