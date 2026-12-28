import 'dart:async';
import 'dart:typed_data';

import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/errors/failures.dart';
import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/core/network/api_client.dart';
import 'package:evergreen/core/utils/create_confirmation_poll.dart';
import 'package:evergreen/features/amcs/data/amc_provider.dart';
import 'package:evergreen/features/amcs/presentation/screens/create_amc_screen.dart';
import 'package:evergreen/features/auth/domain/models/user_model.dart';
import 'package:evergreen/features/tasks/data/task_provider.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/l10n/app_localizations.dart';
import 'package:evergreen/shared/providers/auth_state_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

class _SlowCreateApiClient implements ApiClient {
  _SlowCreateApiClient({
    required this.onPostCreateTask,
    required this.tasksFetcher,
  });

  final Future<Either<Failure, dynamic>> Function(Map<String, dynamic> data)
      onPostCreateTask;
  final List<Map<String, dynamic>> Function() tasksFetcher;

  @override
  Future<Either<Failure, T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    dynamic options,
    T Function(dynamic data)? parser,
  }) async {
    if (path == 'user/createTask') {
      final res = await onPostCreateTask(Map<String, dynamic>.from(data as Map));
      return res as Either<Failure, T>;
    }
    if (path == 'user/getAllTasks') {
      return Right({'data': tasksFetcher()} as T);
    }
    if (path == 'user/getActiveTaskForEquipment') {
      return Right({'data': null} as T);
    }
    return Right({} as T);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ParallelUploadRepo extends EvergreenRepository {
  _ParallelUploadRepo(super.api);

  final List<Completer<String>> uploadCompleters = [];
  int activeUploads = 0;
  int maxConcurrentUploads = 0;

  @override
  Future<String> uploadFile(
    XFile file, {
    required String folderName,
    bool fromBytes = false,
  }) async {
    activeUploads++;
    if (activeUploads > maxConcurrentUploads) {
      maxConcurrentUploads = activeUploads;
    }
    final c = Completer<String>();
    uploadCompleters.add(c);
    try {
      return await c.future;
    } finally {
      activeUploads--;
    }
  }
}

class _SlowAmcRepo implements AmcRepository {
  _SlowAmcRepo(this.onCreate);

  final Future<({backend.Company? company, bool emailSent})> Function(
    CompanyInput input,
  ) onCreate;

  @override
  Future<({backend.Company? company, bool emailSent})> createCompany(
    CompanyInput input, {
    bool omitEmptyOptionals = false,
  }) =>
      onCreate(input);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    TaskActions.createPollInitialDelay = const Duration(milliseconds: 800);
    TaskActions.createPollInterval = const Duration(milliseconds: 1200);
  });

  test('runWithCreateConfirmationPoll resolves early from poll and rejects 4xx cleanly', () async {
    final hang = Completer<String>();
    var checks = 0;
    final result = await runWithCreateConfirmationPoll<String>(
      alreadyExisted: false,
      initialDelay: const Duration(milliseconds: 20),
      interval: const Duration(milliseconds: 20),
      submit: () => hang.future,
      checkCreated: () async {
        checks++;
        return checks >= 1 ? 'created-via-poll' : null;
      },
    );
    expect(result, 'created-via-poll');
    expect(checks, 1);

    await expectLater(
      runWithCreateConfirmationPoll<String>(
        alreadyExisted: false,
        initialDelay: const Duration(milliseconds: 500),
        submit: () async => throw FailureException(
          ServerFailure(message: 'Duplicate record', statusCode: 400),
        ),
        checkCreated: () async => 'should-not-run',
      ),
      throwsA(isA<FailureException>()),
    );
  });

  test('TaskActions.create resolves slow createTask via poll and uploads images in parallel', () async {
    final postCompleter = Completer<Either<Failure, dynamic>>();
    final taskRows = <Map<String, dynamic>>[];

    late _ParallelUploadRepo repo;
    final api = _SlowCreateApiClient(
      onPostCreateTask: (body) {
        taskRows.add({
          'id': 901,
          'status': 'open',
          'task': {
            'id': 901,
            'ticket_no': 'TK-901',
            'name': body['name'],
            'description': body['description'],
            'equipment': {'id': body['equipment_link'], 'name': 'Chiller 1'},
            'created_at': DateTime.now().toUtc().toIso8601String(),
          },
        });
        return postCompleter.future;
      },
      tasksFetcher: () => List.of(taskRows),
    );
    repo = _ParallelUploadRepo(api);

    final container = ProviderContainer(
      overrides: [
        evergreenRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);

    // Pre-populate baseline tasksProvider cache so polling tracks new rows safely.
    await container.read(tasksProvider.future);

    final future = container.read(taskActionsProvider).create(
          equipmentId: 42,
          name: 'Compressor noise',
          description: 'Loud rattle',
          issueType: const backend.IssueType(id: 2, name: 'Cooling'),
          clientId: 7,
          imageFiles: [
            XFile.fromData(
              Uint8List(0),
              name: 'img1.png',
            ),
            XFile.fromData(
              Uint8List(0),
              name: 'img2.png',
            ),
          ],
        );

    // Wait a tick for parallel upload starts.
    await Future<void>.delayed(Duration.zero);
    expect(repo.uploadCompleters.length, 2);
    expect(repo.maxConcurrentUploads, 2);

    for (final c in repo.uploadCompleters) {
      c.complete('https://cdn.example.com/photo.png');
    }

    // Completes from the 800ms background poll even while POST is still pending!
    await future.timeout(const Duration(seconds: 3));
    expect(taskRows.length, 1);

    if (!postCompleter.isCompleted) {
      postCompleter.complete(const Right({'status': true}));
    }
  });

  test('TaskActions.createIndividual resolves slow createTask via poll', () async {
    final postCompleter = Completer<Either<Failure, dynamic>>();
    final taskRows = <Map<String, dynamic>>[];

    final api = _SlowCreateApiClient(
      onPostCreateTask: (body) {
        taskRows.add({
          'id': 902,
          'status': 'open',
          'task': {
            'id': 902,
            'ticket_no': 'IND-902',
            'name': body['name'],
            'description': body['description'],
            'contact_name': body['contact_name'],
            'contact_phone': body['contact_phone'],
            'address': body['address'],
            'created_at': DateTime.now().toUtc().toIso8601String(),
          },
        });
        return postCompleter.future;
      },
      tasksFetcher: () => List.of(taskRows),
    );
    final repo = EvergreenRepository(api);

    final container = ProviderContainer(
      overrides: [
        evergreenRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);

    await container.read(tasksProvider.future);

    final future = container.read(taskActionsProvider).createIndividual(
          name: 'Freezer defrost',
          description: 'Ice buildup',
          priority: TaskPriority.high,
          contactName: 'Ramesh',
          contactPhone: '9876543210',
          address: '10 MG Road',
        );

    await future.timeout(const Duration(seconds: 3));
    expect(taskRows.length, 1);

    if (!postCompleter.isCompleted) {
      postCompleter.complete(const Right({'status': true}));
    }
  });

  testWidgets('CreateAmcScreen resolves slow createCompany via fast poll', (tester) async {
    final createCompleter =
        Completer<({backend.Company? company, bool emailSent})>();
    final companies = <backend.Company>[];

    final router = GoRouter(
      initialLocation: '/list',
      routes: [
        GoRoute(
          path: '/list',
          builder: (_, __) => Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => context.push('/create'),
                child: const Text('OPEN CREATE'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/create',
          builder: (_, __) => const CreateAmcScreen(),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserRoleProvider.overrideWithValue(UserRole.superAdmin),
          companiesProvider.overrideWith((ref) async => List.of(companies)),
          amcRepositoryProvider.overrideWithValue(
            _SlowAmcRepo((input) {
              companies.add(
                backend.Company(
                  id: 303,
                  name: input.name,
                  branchName: input.branchName,
                  email: input.email,
                  gstNumber: input.gstNumber,
                ),
              );
              return createCompleter.future;
            }),
          ),
        ],
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('OPEN CREATE'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Polar Logistics');
    final branchPicker = find.byKey(const Key('companyBranchDropdown'));
    await tester.ensureVisible(branchPicker);
    await tester.tap(branchPicker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chennai').last);
    await tester.pumpAndSettle();
    await tester.enterText(fields.at(1), 'ops@polar.com');
    await tester.enterText(fields.at(2), '29ABCDE1234F1Z5');
    await tester.enterText(fields.at(3), 'Guindy Industrial Estate');
    await tester.enterText(fields.at(4), 'Karthik');
    await tester.enterText(fields.at(5), '9876543210');
    await tester.enterText(fields.at(6), 'karthik@polar.com');
    await tester.pump();

    await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -280));
    await tester.pumpAndSettle();

    final serviceDropdown = find.text('AMC (AMC / Non-AMC / Regular)');
    await tester.tap(serviceDropdown);
    await tester.pumpAndSettle();

    final regularOption = find.text('Regular').last;
    await tester.tap(regularOption);
    await tester.pumpAndSettle();

    final submitBtn = find.text('Create');
    await tester.ensureVisible(submitBtn);
    await tester.tap(submitBtn);
    await tester.pump();

    // Advance past the 800ms initial poll while createCompany is still pending.
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pumpAndSettle();

    expect(find.text('OPEN CREATE'), findsOneWidget);

    if (!createCompleter.isCompleted) {
      createCompleter.complete((company: companies.first, emailSent: true));
    }
    // Let the 4-second _TopNotification banner timer finish cleanly.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });
}
