import 'package:evergreen/core/models/backend_models.dart' as backend;
import 'package:evergreen/features/search/domain/global_search.dart';
import 'package:evergreen/features/tasks/domain/models/task_item.dart';
import 'package:evergreen/features/tasks/presentation/widgets/task_list_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatTicketNo', () {
    test('formats ticket numbers as EG-XXXXX limited to 5 digits', () {
      expect(backend.formatTicketNo('EG-1'), 'EG-00001');
      expect(backend.formatTicketNo('TKT-1'), 'EG-00001');
      expect(backend.formatTicketNo('TKT-12'), 'EG-00012');
      expect(backend.formatTicketNo('EG-42'), 'EG-00042');
      expect(backend.formatTicketNo('TKT-1001'), 'EG-01001');
      expect(backend.formatTicketNo('TKT-12345'), 'EG-12345');
      expect(backend.formatTicketNo('TKT-123456'), 'EG-23456');
      expect(backend.formatTicketNo('EG-2026121700042'), 'EG-00042');
      expect(backend.formatTicketNo('EG-2026-0007'), 'EG-00007');
      expect(backend.formatTicketNo('5'), 'EG-00005');
      expect(backend.formatTicketNo(' 42 '), 'EG-00042');
      expect(backend.formatTicketNo(''), '');
      expect(backend.formatTicketNo('N/A'), 'N/A');
    });

    test('exposes displayTicketNo on models and preserves raw ticketNo', () {
      final active = backend.ActiveEquipmentTask.fromJson({
        'id': 1,
        'ticket_no': 'EG-9',
        'name': 'Pump issue',
        'status': 'open',
      });
      expect(active.ticketNo, 'EG-9');
      expect(active.displayTicketNo, 'EG-00009');

      final serviceTask = backend.ServiceTask.fromJson({
        'id': 10,
        'status': 'open',
        'task': {
          'id': 10,
          'ticket_no': 'TKT-202600042',
          'name': '',
          'description': 'Check motor',
        },
      });
      expect(serviceTask.ticketNo, 'TKT-202600042');
      expect(serviceTask.displayTicketNo, 'EG-00042');

      final item = TaskItem.fromService(serviceTask);
      expect(item.displayTicketNo, 'EG-00042');
      expect(item.title, 'Ticket EG-00042');
      expect(item.matchesQuery('EG-00042'), isTrue);
      expect(item.matchesQuery('00042'), isTrue);
      expect(item.matchesQuery('TKT-202600042'), isTrue);

      final searchValues =
          taskSearchFields(serviceTask).whereType<String>().toList();
      expect(
        searchValues,
        containsAll(['TKT-202600042', '#TKT-202600042', 'EG-00042', '#EG-00042']),
      );
    });
  });

  testWidgets('TaskListCard displays 5-digit EG ticket ID', (tester) async {
    final item = TaskItem(
      id: '7',
      title: 'Compressor trip',
      equipment: 'Chiller A',
      companyName: 'Acme Corp',
      ticketNo: 'TKT-1234567',
      status: TaskStatus.open,
      createdAt: DateTime(2026, 12, 1),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TaskListCard(
            task: item,
            onTap: () {},
          ),
        ),
      ),
    );

    expect(find.textContaining('EG-34567', findRichText: true), findsOneWidget);
  });
}
