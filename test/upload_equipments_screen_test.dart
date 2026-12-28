import 'package:evergreen/core/data/evergreen_repository.dart';
import 'package:evergreen/core/models/backend_models.dart';
import 'package:evergreen/features/amcs/data/equipment_provider.dart';
import 'package:evergreen/features/upload/data/xlsx_template.dart';
import 'package:evergreen/features/upload/presentation/screens/upload_equipments_screen.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _RecordingEquipmentApi implements EquipmentApi {
  int uploadCalls = 0;
  String? lastFileName;
  List<int>? lastFileBytes;
  int? lastCompanyId;

  @override
  Future<UploadResult> uploadEquipmentExcel({
    required String? filePath,
    required List<int>? fileBytes,
    required String fileName,
    required int companyId,
  }) async {
    uploadCalls++;
    lastFileName = fileName;
    lastFileBytes = fileBytes;
    lastCompanyId = companyId;
    return const UploadResult(
      message: 'Equipment uploaded',
      added: 2,
      skipped: 0,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final canPop in [true, false]) {
    testWidgets(
        'UploadEquipmentsScreen mobile uploads without GoError when canPop=$canPop',
        (tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final api = _RecordingEquipmentApi();
      final sampleBytes = buildXlsxTemplate(
        equipmentTemplateHeaders,
        rows: equipmentSampleRows,
      );

      final router = GoRouter(
        initialLocation: canPop ? '/home' : '/upload-equipments',
        routes: [
          GoRoute(
            path: '/home',
            builder: (ctx, __) => Scaffold(
              body: TextButton(
                onPressed: () => ctx.push('/upload-equipments'),
                child: const Text('Home'),
              ),
            ),
          ),
          GoRoute(
            path: '/upload-equipments',
            builder: (_, __) => UploadEquipmentsScreen(
              isWebOverride: false,
              filePickerOverride: () async => PlatformFile(
                name: 'equipments.xlsx',
                size: sampleBytes.length,
                bytes: sampleBytes,
              ),
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            equipmentApiProvider.overrideWithValue(api),
            companiesProvider.overrideWith(
              (_) async => const [
                Company(
                  id: 42,
                  name: 'Acme Cold',
                  branchName: 'Hyderabad',
                ),
              ],
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      if (canPop) {
        await tester.tap(find.text('Home'));
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('Company Name'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Acme Cold').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Drop your File here'));
      await tester.tap(find.text('Drop your File here'));
      await tester.pumpAndSettle();
      expect(find.text('equipments.xlsx'), findsOneWidget);

      await tester.ensureVisible(find.text('Submit'));
      await tester.tap(find.text('Submit'));
      await tester.pumpAndSettle();

      expect(api.uploadCalls, 1);
      expect(api.lastCompanyId, 42);
      expect(api.lastFileName, 'equipments.xlsx');
      expect(api.lastFileBytes, isNotNull);
      expect(tester.takeException(), isNull);
      expect(find.text('There is nothing to pop'), findsNothing);
      expect(
        find.text('Equipment data uploaded successfully!'),
        findsOneWidget,
      );
      if (canPop) {
        expect(find.text('Home'), findsOneWidget);
      } else {
        expect(find.text('Upload result'), findsOneWidget);
      }
    });
  }
}
