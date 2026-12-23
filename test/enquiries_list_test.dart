import 'package:evergreen/core/network/api_client.dart';
import 'package:evergreen/features/enquiries/data/enquiries_repository.dart';
import 'package:evergreen/features/enquiries/domain/enquiry.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoApi implements ApiClient {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _FakeEnquiriesRepository extends EnquiriesRepository {
  _FakeEnquiriesRepository() : super(_NoApi());

  @override
  Future<List<Enquiry>> fetchGuestRepairBookings({
    int page = 1,
    int limit = 20,
  }) async =>
      const [
        Enquiry(
          tokenId: '1',
          customerName: 'Repair One',
          phone: '9000000001',
          requestType: 'Book a Repair',
        ),
        Enquiry(
          tokenId: '2',
          customerName: 'Repair Two',
          phone: '9000000002',
          requestType: 'Book a Repair',
        ),
      ];

  @override
  Future<List<Enquiry>> fetchFreeEstimates() async => const [
        Enquiry(
          tokenId: '1',
          customerName: 'Estimate One',
          phone: '9000000003',
          requestType: 'Get Estimate',
        ),
      ];
}

void main() {
  test('estimates are kept when their id matches a repair booking id', () async {
    final container = ProviderContainer(
      overrides: [
        enquiriesRepositoryProvider
            .overrideWithValue(_FakeEnquiriesRepository()),
      ],
    );
    addTearDown(container.dispose);

    final all = await container.read(enquiriesListProvider.future);

    expect(all.map((e) => e.customerName),
        containsAll(['Repair One', 'Repair Two', 'Estimate One']));
    expect(all.length, 3);
  });
}
