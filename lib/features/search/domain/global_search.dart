import 'package:flutter/foundation.dart' show kIsWeb;

import '../../../core/auth/permissions.dart';
import '../../../core/models/backend_models.dart';
import '../../../core/router/routes.dart';
import '../../auth/domain/models/user_model.dart';

/// The result groups shown as tabs on the global search screen.
enum SearchTab {
  companies(kIsWeb ? 'AMCs' : 'Companies'),
  equipments('Equipments'),
  tasks('Tasks'),
  reports('Reports'),
  serviceEngineers('Service Engineers');

  const SearchTab(this.label);
  final String label;
}

/// Tabs [role] may see: each tab's results open a screen the role is allowed
/// to reach, and its data comes from an endpoint the backend serves to it.
List<SearchTab> searchTabsFor(UserRole role) => [
      // Client / Company Manager already have Company's List — hide Companies
      // from Search so they only browse Equipments, Tasks and Reports here.
      if (Permissions.canAccessRoute(role, Routes.amcs) && !role.isClientSide)
        SearchTab.companies,
      SearchTab.equipments,
      SearchTab.tasks,
      SearchTab.reports,
      // `getAllUser` lists service engineers only for admins and senior
      // service engineers.
      if (Permissions.canAccessRoute(role, Routes.technicianTasks) &&
          role != UserRole.technician &&
          role != UserRole.coldRoomTechnician)
        SearchTab.serviceEngineers,
    ];

/// Tabs shown by the web Search module. Technician roles get Tasks and Reports
/// on web; every other role keeps [searchTabsFor].
List<SearchTab> webSearchTabsFor(UserRole role) => role.isTechnicianLevel
    ? const [SearchTab.tasks, SearchTab.reports]
    : searchTabsFor(role);

/// Tabs shown by the mobile Search module. Technician and Jr. Service
/// Engineer see Tasks and Reports. Every other role keeps its existing tabs.
List<SearchTab> mobileSearchTabsFor(UserRole role) {
  if (role == UserRole.technician || role == UserRole.seniorTechnician) {
    return const [SearchTab.tasks, SearchTab.reports];
  }
  final tabs = searchTabsFor(role);
  if (role.isTechnicianLevel) {
    return tabs.where((t) => t != SearchTab.equipments).toList();
  }
  return tabs;
}

/// Technician visibility rule for `getAllTasks` rows, mirroring
/// `TaskItem.visibleToTechnician`: unassigned open tickets are visible to
/// every eligible technician; assigned or accepted tickets only to their
/// owner.
bool taskVisibleToTechnician(ServiceTask task, int userId) {
  final ownerId = task.acceptedBy?.id ?? task.technician?.id;
  if (ownerId == null) return task.status == TaskStatus.open;
  return ownerId == userId;
}

/// Whether every whitespace-separated word of [query] appears
/// (case-insensitively) in at least one of [fields]. A blank query matches
/// everything.
bool matchesQuery(String query, Iterable<String?> fields) {
  final words =
      query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  if (words.isEmpty) return true;
  final haystack = fields
      .where((f) => f != null && f.isNotEmpty)
      .map((f) => f!.toLowerCase())
      .join('\n');
  return words.every(haystack.contains);
}

/// The items of [items] whose [fields] match [query], in their original order.
List<T> filterByQuery<T>(
  Iterable<T> items,
  String query,
  Iterable<String?> Function(T item) fields,
) =>
    [
      for (final item in items)
        if (matchesQuery(query, fields(item))) item,
    ];

Iterable<String?> companySearchFields(Company c) => [
      c.name,
      c.branchName,
      c.location,
      c.gstNumber,
      c.serviceType?.label,
      c.amcType?.label,
      c.poc?.name,
      c.poc?.phone,
      c.pocEmail,
    ];

/// [companyName] covers equipment rows that arrive without a nested company.
/// Matches name, make, model, serials, floor, location, description, and
/// related equipment metadata so Search can find a unit by any of those.
Iterable<String?> equipmentSearchFields(Equipment e, {String? companyName}) => [
      e.name,
      e.make,
      e.model,
      e.serialNumber,
      e.egSerialNumber,
      e.location,
      e.floor,
      e.description,
      e.specifications,
      e.type,
      e.manufacturerDate?.year.toString(),
      e.tmFrequency?.label,
      e.tmFrequency?.key,
      e.status.label,
      e.company?.name,
      e.company?.branchName,
      e.company?.location,
      companyName,
    ];

Iterable<String?> taskSearchFields(ServiceTask t) {
  final contact = taskContact(t);
  return [
    t.ticketNo,
    if (t.ticketNo.isNotEmpty) '#${t.ticketNo}',
    t.displayTicketNo,
    if (t.displayTicketNo.isNotEmpty) '#${t.displayTicketNo}',
    if (t.id > 0) '${t.id}',
    if (t.id > 0) '#${t.id}',
    if ((t.taskUserId ?? 0) > 0) '${t.taskUserId}',
    if ((t.taskUserId ?? 0) > 0) '#${t.taskUserId}',
    t.name,
    t.description,
    t.company?.name,
    t.company?.branchName,
    t.equipment?.name,
    t.equipment?.egSerialNumber,
    t.equipment?.serialNumber,
    t.status.label,
    t.technician?.name,
    t.client?.name,
    t.manager?.name,
    contact.name,
    contact.phone,
    contact.address,
  ];
}

/// Searchable fields for a ticket's Service Report entry in the Reports tab.
Iterable<String?> reportSearchFields(ServiceTask t) => taskSearchFields(t);

Iterable<String?> engineerSearchFields(User u) => [
      u.name,
      u.phone,
      u.email,
      engineerDesignation(u),
    ];

/// Display designation; older rows may still store "Junior Technician".
String engineerDesignation(User u) {
  if (u.role.isTechnicianLevel) return u.role.label;
  final d = u.designation?.trim() ?? '';
  return d.isEmpty ? u.role.label : d;
}

/// Contact details stored on individual (non-company) tickets. They live on
/// the `tasks` row, which `getAllTasks` nests under `task`.
({String? name, String? phone, String? address}) taskContact(ServiceTask t) {
  final nested = t.raw['task'];
  final row = nested is Map ? nested : t.raw;
  String? read(String key) {
    final v = row[key]?.toString().trim();
    return v == null || v.isEmpty ? null : v;
  }

  return (
    name: read('contact_name'),
    phone: read('contact_phone'),
    address: read('address'),
  );
}
