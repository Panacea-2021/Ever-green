import 'package:evergreen/features/amcs/data/equipment_provider.dart';
import 'package:evergreen/features/upload/data/xlsx_template.dart';
import 'package:evergreen/features/upload/presentation/screens/upload_technicians_screen.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _RecordingEquipmentApi implements EquipmentApi {
  int uploadCalls = 0;
  String? lastFileName;
  List<int>? lastFileBytes;

  @override
  Future<UploadResult> uploadTechnicianExcel({
    required String? filePath,
    required List<int>? fileBytes,
    required String fileName,
  }) async {
    uploadCalls++;
    lastFileName = fileName;
    lastFileBytes = fileBytes;
    return const UploadResult(
      message: 'Service engineers uploaded',
      added: 2,
      skipped: 0,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final isWeb in [true, false]) {
    final surface = isWeb ? 'web' : 'mobile';

    testWidgets(
        'UploadTechniciansScreen ($surface) uploads without GoError when ${isWeb ? "cannot pop" : "can pop"}',
        (tester) async {
      tester.view.physicalSize =
          isWeb ? const Size(1280, 1000) : const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final api = _RecordingEquipmentApi();
      final sampleBytes = buildXlsxTemplate(
        technicianTemplateHeaders,
        rows: technicianSampleRows,
      );

      final router = GoRouter(
        initialLocation: isWeb ? '/upload-technicians' : '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (ctx, __) => Scaffold(
              body: TextButton(
                onPressed: () => ctx.push('/upload-technicians'),
                child: const Text('Home'),
              ),
            ),
          ),
          GoRoute(
            path: '/upload-technicians',
            builder: (_, __) => UploadTechniciansScreen(
              isWebOverride: isWeb,
              filePickerOverride: () async => PlatformFile(
                name: 'engineers.xlsx',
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
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      if (!isWeb) {
        await tester.tap(find.text('Home'));
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('Drop your File here'));
      await tester.pumpAndSettle();
      expect(find.text('engineers.xlsx'), findsOneWidget);

      await tester.tap(find.text('Submit'));
      await tester.pumpAndSettle();

      expect(api.uploadCalls, 1);
      expect(api.lastFileName, 'engineers.xlsx');
      expect(api.lastFileBytes, isNotNull);
      expect(tester.takeException(), isNull);
      expect(find.text('There is nothing to pop'), findsNothing);
      expect(
        find.text('Service engineers data uploaded successfully!'),
        findsOneWidget,
      );
      if (isWeb) {
        expect(find.text('Upload result'), findsOneWidget);
        expect(find.text('Added: 2   Skipped: 0'), findsOneWidget);
      } else {
        expect(find.text('Home'), findsOneWidget);
      }
    });
  }
}
