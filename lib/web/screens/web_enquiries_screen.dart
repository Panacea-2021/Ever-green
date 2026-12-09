import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/permissions.dart';
import '../../core/router/routes.dart';
import '../../features/enquiries/data/enquiries_repository.dart';
import '../../features/enquiries/domain/enquiry.dart';
import '../../shared/providers/auth_state_provider.dart';
import '../widgets/enquiry_bulk_upload_dialog.dart';
import '../widgets/web_header_actions.dart';

/// Web-only Enquiries page: lists customer repair enquiries from the backend.
class WebEnquiriesScreen extends ConsumerStatefulWidget {
  const WebEnquiriesScreen({super.key});

  @override
  ConsumerState<WebEnquiriesScreen> createState() => _WebEnquiriesScreenState();
}

class _WebEnquiriesScreenState extends ConsumerState<WebEnquiriesScreen>
    with WebHeaderActionsMixin {
  final TextEditingController _searchController = TextEditingController();
  String _search = '';
  EnquiryStatus? _statusFilter;
  String? _requestTypeFilter; // null = All
  final int _page = 1;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<List<Enquiry>> _load() async {
    final repo = ref.read(enquiriesRepositoryProvider);
    final results = await Future.wait([
      repo.fetchGuestRepairBookings(page: _page),
      repo.fetchFreeEstimates(),
    ]);
    final seen = <String>{};
    final all = <Enquiry>[];
    for (final e in [...results[0], ...results[1]]) {
      if (seen.add(e.tokenId)) all.add(e);
    }
    all.sort((a, b) {
      final da = a.submissionDate;
      final db = b.submissionDate;
      if (da == null && db == null) return 0;
      if (da == null) return 1;
      if (db == null) return -1;
      return db.compareTo(da);
    });
    return all.where((e) {
      final matchesSearch = _search.trim().isEmpty ||
          e.customerName.toLowerCase().contains(_search.trim().toLowerCase()) ||
          e.phone.toLowerCase().contains(_search.trim().toLowerCase()) ||
          (e.email?.toLowerCase().contains(_search.trim().toLowerCase()) ?? false);
      final matchesStatus = _statusFilter == null || e.status == _statusFilter;
      final norm = (e.requestType ?? '').toLowerCase().trim();
      final matchesType = _requestTypeFilter == null ||
          norm == _requestTypeFilter!.toLowerCase().trim() ||
          (_requestTypeFilter == 'Book a Repair' && norm.contains('repair')) ||
          (_requestTypeFilter == 'Get Estimate' && norm.contains('estimate'));
      return matchesSearch && matchesStatus && matchesType;
    }).toList();
  }

  Future<void> _openBulkUpload() async {
    final uploaded = await showEnquiryBulkUploadDialog(context);
    if (uploaded == true && mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(currentUserRoleProvider);
    if (!Permissions.canViewReports(role)) {
      setHeaderActions(const []);
      return const Center(child: Text('Access denied'));
    }
    setHeaderActions([
      WebHeaderAction(
        label: 'Bulk Upload',
        icon: Icons.cloud_upload_outlined,
        onPressed: _openBulkUpload,
      ),
    ]);

    return Padding(
      padding: const EdgeInsets.all(24),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildToolbar(),
            const SizedBox(height: 16),
            FutureBuilder<List<Enquiry>>(
              future: _load(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const SizedBox(
                    height: 200,
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snapshot.hasError) {
                  return SizedBox(
                    height: 200,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.cloud_off_outlined, size: 48, color: Colors.grey),
                          const SizedBox(height: 12),
                          Text('Failed to load enquiries: ${snapshot.error}', textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          ElevatedButton(onPressed: () => setState(() {}), child: const Text('Retry')),
                        ],
                      ),
                    ),
                  );
                }
                final items = snapshot.data ?? const [];
                if (items.isEmpty) {
                  return const SizedBox(
                    height: 200,
                    child: Center(child: Text('No enquiries found.')),
                  );
                }
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    headingRowColor: WidgetStateProperty.all(const Color(0xFF106220).withValues(alpha: 0.08)),
                    columns: const [
                      DataColumn(label: Text('Action', style: TextStyle(fontWeight: FontWeight.bold))),
                      DataColumn(label: Text('Token ID', style: TextStyle(fontWeight: FontWeight.bold))),
                      DataColumn(label: Text('Request Type', style: TextStyle(fontWeight: FontWeight.bold))),
                      DataColumn(label: Text('Customer Name', style: TextStyle(fontWeight: FontWeight.bold))),
                      DataColumn(label: Text('Phone Number', style: TextStyle(fontWeight: FontWeight.bold))),
                      DataColumn(label: Text('Equipment', style: TextStyle(fontWeight: FontWeight.bold))),
                      DataColumn(label: Text('Status', style: TextStyle(fontWeight: FontWeight.bold))),
                      DataColumn(label: Text('Technician', style: TextStyle(fontWeight: FontWeight.bold))),
                    ],
                    rows: items.map((e) {
                      return DataRow(
                        cells: [
                          DataCell(
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // View Details Button
                                Tooltip(
                                  message: 'View Details & Manage',
                                  child: IconButton(
                                    icon: const Icon(Icons.visibility, color: Color(0xFF106220), size: 20),
                                    onPressed: () => _showDetails(e),
                                  ),
                                ),
                                // Quick Create Task Button
                                if (!e.isConverted)
                                  Tooltip(
                                    message: 'Create Task',
                                    child: IconButton(
                                      icon: const Icon(Icons.add_task, color: Color(0xFF1565C0), size: 20),
                                      onPressed: () => _showDetails(e),
                                    ),
                                  ),
                                if (e.isConverted)
                                  const Tooltip(
                                    message: 'Task Already Created',
                                    child: Icon(Icons.check_circle, color: Color(0xFF106220), size: 20),
                                  ),
                              ],
                            ),
                          ),
                          DataCell(Text(e.tokenId, style: const TextStyle(fontWeight: FontWeight.w500))),
                          DataCell(
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: (e.requestType ?? '').toLowerCase().contains('repair')
                                    ? const Color(0xFF1565C0).withValues(alpha: 0.1)
                                    : const Color(0xFF6A1B9A).withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                e.requestType ?? '-',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: (e.requestType ?? '').toLowerCase().contains('repair')
                                      ? const Color(0xFF1565C0)
                                      : const Color(0xFF6A1B9A),
                                ),
                              ),
                            ),
                          ),
                          DataCell(Text(e.customerName)),
                          DataCell(Text(e.phone)),
                          DataCell(Text(_cleanEquipmentName(e.equipment))),
                          DataCell(
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: _getStatusColor(e.status).withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                e.status.label,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: _getStatusColor(e.status),
                                ),
                              ),
                            ),
                          ),
                          DataCell(
                            e.assignedTechnician != null
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      CircleAvatar(
                                        radius: 12,
                                        backgroundColor: const Color(0xFF106220).withValues(alpha: 0.15),
                                        child: Text(
                                          e.assignedTechnician!.name.isNotEmpty
                                              ? e.assignedTechnician!.name[0].toUpperCase()
                                              : '?',
                                          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF106220)),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(e.assignedTechnician!.name, style: const TextStyle(fontSize: 13)),
                                    ],
                                  )
                                : const Text('-', style: TextStyle(color: Colors.grey)),
                          ),
                        ],
                      );
                    }).toList(),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToolbar() {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _searchController,
            decoration: const InputDecoration(
              hintText: 'Search by name, phone or email',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => _search = v),
          ),
        ),
        const SizedBox(width: 12),
        DropdownButton<String?>(
          value: _requestTypeFilter,
          hint: const Text('All Types'),
          items: const [
            DropdownMenuItem<String?>(value: null, child: Text('All Types')),
            DropdownMenuItem<String?>(value: 'Book a Repair', child: Text('Book a Repair')),
            DropdownMenuItem<String?>(value: 'Get Estimate', child: Text('Get Estimate')),
          ],
          onChanged: (v) => setState(() => _requestTypeFilter = v),
        ),
        const SizedBox(width: 12),
        DropdownButton<EnquiryStatus?>(
          value: _statusFilter,
          hint: const Text('All Statuses'),
          items: [
            const DropdownMenuItem<EnquiryStatus?>(value: null, child: Text('All Statuses')),
            ...EnquiryStatus.values.map(
              (s) => DropdownMenuItem<EnquiryStatus?>(value: s, child: Text(s.label)),
            ),
          ],
          onChanged: (v) => setState(() => _statusFilter = v),
        ),
      ],
    );
  }

  Color _getStatusColor(EnquiryStatus status) {
    switch (status) {
      case EnquiryStatus.pending:
        return const Color(0xFFE08600);
      case EnquiryStatus.underReview:
        return const Color(0xFF1565C0);
      case EnquiryStatus.confirmed:
        return const Color(0xFF106220);
      case EnquiryStatus.completed:
        return const Color(0xFF106220);
      case EnquiryStatus.contacted:
        return const Color(0xFF6A1B9A);
      case EnquiryStatus.rejected:
        return const Color(0xFFD32F2F);
      case EnquiryStatus.cancelled:
        return const Color(0xFF6B6B6B);
    }
  }

  String _cleanEquipmentName(String? equipment) {
    if (equipment == null || equipment.isEmpty) return '-';
    final regex = RegExp(r'\(id:\s*\d+,\s*name:\s*([^)]+)\)');
    final match = regex.firstMatch(equipment);
    if (match != null) return match.group(1)?.trim() ?? equipment;
    final regex2 = RegExp(r'\{id:\s*\d+,\s*name:\s*([^}]+)\}');
    final match2 = regex2.firstMatch(equipment);
    if (match2 != null) return match2.group(1)?.trim() ?? equipment;
    return equipment;
  }

  void _openCreateIndividualTask(Enquiry e) {
    final titleParts = <String>[
      if ((e.equipment ?? '').trim().isNotEmpty) e.equipment!.trim(),
      if ((e.service ?? '').trim().isNotEmpty) e.service!.trim(),
    ];
    final title = titleParts.isNotEmpty
        ? titleParts.join(' - ')
        : (e.requestType ?? '').trim();
    final descParts = <String>[
      if ((e.problemDescription ?? '').trim().isNotEmpty)
        e.problemDescription!.trim(),
      if ((e.equipment ?? '').trim().isNotEmpty)
        'Equipment: ${e.equipment!.trim()}',
      if ((e.email ?? '').trim().isNotEmpty) 'Email: ${e.email!.trim()}',
      if (e.tokenId.trim().isNotEmpty) 'Enquiry Token: #${e.tokenId.trim()}',
    ];
    context.go(
      Routes.createIndividualTask,
      extra: <String, dynamic>{
        'contactName': e.customerName.trim(),
        'contactPhone': e.phone.trim(),
        'title': title,
        'description': descParts.join('\n'),
      },
    );
  }

  void _showDetails(Enquiry e) {
    final isRepair = (e.requestType ?? '').toLowerCase().contains('repair');
    showDialog<void>(
      context: context,
      builder: (ctx) => _EnquiryDetailsDialog(
        enquiry: e,
        isRepair: isRepair,
        onRefresh: () => setState(() {}),
      ),
    );
  }
}

class _EnquiryDetailsDialog extends ConsumerStatefulWidget {
  final Enquiry enquiry;
  final bool isRepair;
  final VoidCallback onRefresh;
  const _EnquiryDetailsDialog({
    required this.enquiry,
    required this.isRepair,
    required this.onRefresh,
  });

  @override
  ConsumerState<_EnquiryDetailsDialog> createState() => _EnquiryDetailsDialogState();
}

class _EnquiryDetailsDialogState extends ConsumerState<_EnquiryDetailsDialog> {
  Enquiry? _loaded;
  bool _loading = false;
  bool _updating = false;
  bool _assigningTechnician = false;
  bool _convertingToTask = false;
  String? _error;
  
  // Technicians list for dropdown
  List<Map<String, dynamic>> _technicians = [];
  bool _loadingTechnicians = false;
  int? _selectedTechnicianId;
  
  // Search functionality
  final TextEditingController _techSearchController = TextEditingController();
  String _techSearchQuery = '';
  bool _showTechDropdown = false;

  static const Color _green = Color(0xFF106220);
  static const Color _danger = Color(0xFFD32F2F);

  @override
  void initState() {
    super.initState();
    _selectedTechnicianId = widget.enquiry.assignedTechnicianId;
    if (!widget.isRepair) {
      _fetch();
    }
    _loadTechnicians();
  }

  @override
  void dispose() {
    _techSearchController.dispose();
    super.dispose();
  }

  Future<void> _loadTechnicians() async {
    setState(() => _loadingTechnicians = true);
    try {
      final repo = ref.read(enquiriesRepositoryProvider);
      final technicians = await repo.fetchTechnicians();
      if (mounted) {
        setState(() {
          _technicians = technicians;
          _loadingTechnicians = false;
        });
      }
    } catch (err) {
      if (mounted) {
        setState(() => _loadingTechnicians = false);
      }
    }
  }

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = ref.read(enquiriesRepositoryProvider);
      final e = await repo.fetchFreeEstimate(widget.enquiry.tokenId);
      if (!mounted) return;
      setState(() {
        _loaded = e;
        _selectedTechnicianId = e.assignedTechnicianId;
        _loading = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.toString();
        _loading = false;
      });
    }
  }

  Enquiry get _e => _loaded ?? widget.enquiry;

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Delete enquiry?', style: TextStyle(fontFamily: 'Montserrat', fontWeight: FontWeight.w600)),
        content: const Text('This action cannot be undone.', style: TextStyle(fontFamily: 'Montserrat')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final repo = ref.read(enquiriesRepositoryProvider);
      if (widget.isRepair) {
        await repo.deleteGuestRepairBooking(widget.enquiry.tokenId);
      } else {
        await repo.deleteFreeEstimate(widget.enquiry.tokenId);
      }
      if (mounted) {
        Navigator.pop(context);
        widget.onRefresh();
      }
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Delete failed: $err')));
      }
    }
  }

  Future<void> _updateStatus(EnquiryStatus newStatus) async {
    if (newStatus == _e.status) return;
    setState(() => _updating = true);
    try {
      final repo = ref.read(enquiriesRepositoryProvider);
      if (widget.isRepair) {
        await repo.updateGuestRepairBookingStatus(widget.enquiry.tokenId, newStatus);
      } else {
        await repo.updateFreeEstimateStatus(widget.enquiry.tokenId, newStatus);
      }
      if (mounted) {
        Navigator.pop(context);
        widget.onRefresh();
      }
    } catch (err) {
      if (mounted) {
        setState(() => _updating = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Update failed: $err')));
      }
    }
  }

  Future<void> _assignTechnician(int? technicianId) async {
    if (technicianId == _selectedTechnicianId) return;
    setState(() => _assigningTechnician = true);
    try {
      final repo = ref.read(enquiriesRepositoryProvider);
      if (widget.isRepair) {
        await repo.assignTechnicianToGuestRepairBooking(widget.enquiry.tokenId, technicianId);
      } else {
        await repo.assignTechnicianToFreeEstimate(widget.enquiry.tokenId, technicianId);
      }
      if (mounted) {
        setState(() {
          _selectedTechnicianId = technicianId;
          _assigningTechnician = false;
          _showTechDropdown = false;
          _techSearchController.clear();
          _techSearchQuery = '';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(technicianId != null ? 'Technician assigned successfully' : 'Technician unassigned'),
            backgroundColor: _green,
          ),
        );
        widget.onRefresh();
      }
    } catch (err) {
      if (mounted) {
        setState(() => _assigningTechnician = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Assignment failed: $err')));
      }
    }
  }

  List<Map<String, dynamic>> get _filteredTechnicians {
    if (_techSearchQuery.isEmpty) return _technicians;
    final query = _techSearchQuery.toLowerCase();
    return _technicians.where((tech) {
      final name = '${tech['name'] ?? ''}'.toLowerCase();
      final phone = '${tech['phone'] ?? ''}'.toLowerCase();
      return name.contains(query) || phone.contains(query);
    }).toList();
  }

  Widget _buildTechnicianSelector() {
    if (_loadingTechnicians) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0xFFE0E0E0)),
          borderRadius: BorderRadius.circular(12),
          color: const Color(0xFFF8F9FA),
        ),
        child: const Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2, color: _green),
          ),
        ),
      );
    }

    // Get selected technician info
    Map<String, dynamic>? selectedTech;
    if (_selectedTechnicianId != null) {
      selectedTech = _technicians.firstWhere(
        (t) => t['id'] == _selectedTechnicianId,
        orElse: () => <String, dynamic>{},
      );
      if (selectedTech.isEmpty) selectedTech = null;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Current selection / Search input
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            border: Border.all(color: _showTechDropdown ? _green : const Color(0xFFE0E0E0)),
            borderRadius: BorderRadius.circular(12),
            color: const Color(0xFFF8F9FA),
          ),
          child: _showTechDropdown
              ? TextField(
                  controller: _techSearchController,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: 'Search by name or phone...',
                    hintStyle: const TextStyle(fontFamily: 'Montserrat', fontSize: 14, color: Color(0xFF9E9E9E)),
                    prefixIcon: const Icon(Icons.search, color: _green, size: 20),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        setState(() {
                          _showTechDropdown = false;
                          _techSearchController.clear();
                          _techSearchQuery = '';
                        });
                      },
                    ),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  ),
                  style: const TextStyle(fontFamily: 'Montserrat', fontSize: 14),
                  onChanged: (v) => setState(() => _techSearchQuery = v),
                )
              : InkWell(
                  onTap: _assigningTechnician ? null : () => setState(() => _showTechDropdown = true),
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      children: [
                        if (selectedTech != null) ...[
                          CircleAvatar(
                            radius: 14,
                            backgroundColor: _green.withValues(alpha: 0.15),
                            child: Text(
                              '${selectedTech['name'] ?? 'U'}'.substring(0, 1).toUpperCase(),
                              style: const TextStyle(
                                fontFamily: 'Montserrat',
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: _green,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${selectedTech['name'] ?? 'Unknown'}',
                                  style: const TextStyle(
                                    fontFamily: 'Montserrat',
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                Text(
                                  '${selectedTech['phone'] ?? ''}',
                                  style: const TextStyle(
                                    fontFamily: 'Montserrat',
                                    fontSize: 11,
                                    color: Color(0xFF6B6B6B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ] else ...[
                          const Icon(Icons.person_off_outlined, size: 18, color: Color(0xFF6B6B6B)),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'Not Assigned - Click to search',
                              style: TextStyle(
                                fontFamily: 'Montserrat',
                                fontSize: 14,
                                fontStyle: FontStyle.italic,
                                color: Color(0xFF6B6B6B),
                              ),
                            ),
                          ),
                        ],
                        if (_assigningTechnician)
                          const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: _green),
                          )
                        else
                          const Icon(Icons.keyboard_arrow_down, color: Color(0xFF6B6B6B)),
                      ],
                    ),
                  ),
                ),
        ),
        // Dropdown list
        if (_showTechDropdown)
          Container(
            margin: const EdgeInsets.only(top: 4),
            constraints: const BoxConstraints(maxHeight: 250),
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFFE0E0E0)),
              borderRadius: BorderRadius.circular(12),
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.1),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: ListView(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                children: [
                  // Not Assigned option
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.person_off_outlined, size: 20, color: Color(0xFF6B6B6B)),
                    title: const Text(
                      'Not Assigned',
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 14,
                        fontStyle: FontStyle.italic,
                        color: Color(0xFF6B6B6B),
                      ),
                    ),
                    selected: _selectedTechnicianId == null,
                    selectedTileColor: _green.withValues(alpha: 0.08),
                    onTap: () => _assignTechnician(null),
                  ),
                  const Divider(height: 1),
                  // Filtered technicians
                  if (_filteredTechnicians.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(
                        child: Text(
                          'No technicians found',
                          style: TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 13,
                            color: Color(0xFF6B6B6B),
                          ),
                        ),
                      ),
                    )
                  else
                    ..._filteredTechnicians.map((tech) => ListTile(
                      dense: true,
                      leading: CircleAvatar(
                        radius: 14,
                        backgroundColor: _green.withValues(alpha: 0.15),
                        child: Text(
                          '${tech['name'] ?? 'U'}'.substring(0, 1).toUpperCase(),
                          style: const TextStyle(
                            fontFamily: 'Montserrat',
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _green,
                          ),
                        ),
                      ),
                      title: Text(
                        '${tech['name'] ?? 'Unknown'}',
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      subtitle: Text(
                        '${tech['phone'] ?? ''}',
                        style: const TextStyle(
                          fontFamily: 'Montserrat',
                          fontSize: 11,
                          color: Color(0xFF6B6B6B),
                        ),
                      ),
                      selected: _selectedTechnicianId == tech['id'],
                      selectedTileColor: _green.withValues(alpha: 0.08),
                      onTap: () => _assignTechnician(tech['id'] as int),
                    ),),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _convertToTask() async {
    if (_e.isConverted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This enquiry has already been converted to a task')),
      );
      return;
    }
    
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Create Task from Enquiry?', style: TextStyle(fontFamily: 'Montserrat', fontWeight: FontWeight.w600)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('This will create a new task with:', style: TextStyle(fontFamily: 'Montserrat')),
            const SizedBox(height: 12),
            _confirmDetail('Customer', _e.customerName),
            _confirmDetail('Phone', _e.phone),
            _confirmDetail('Equipment', _cleanEquipmentName(_e.equipment)),
            _confirmDetail('Service', _e.service ?? '-'),
            if (_selectedTechnicianId != null) ...[
              const SizedBox(height: 8),
              _confirmDetail('Assigned To', _getTechnicianName(_selectedTechnicianId)),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: _green),
            child: const Text('Create Task', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    
    if (confirmed != true) return;
    
    setState(() => _convertingToTask = true);
    try {
      final repo = ref.read(enquiriesRepositoryProvider);
      Map<String, dynamic> result;
      if (widget.isRepair) {
        result = await repo.convertGuestRepairBookingToTask(widget.enquiry.tokenId);
      } else {
        result = await repo.convertFreeEstimateToTask(widget.enquiry.tokenId);
      }
      if (mounted) {
        Navigator.pop(context);
        widget.onRefresh();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Task created successfully! Ticket: ${result['ticket_no'] ?? 'N/A'}'),
            backgroundColor: _green,
            action: SnackBarAction(
              label: 'View Task Board',
              textColor: Colors.white,
              onPressed: () {
                // Navigate to task board
                Navigator.pushNamed(context, Routes.taskBoard);
              },
            ),
          ),
        );
      }
    } catch (err) {
      if (mounted) {
        setState(() => _convertingToTask = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed to create task: $err')));
      }
    }
  }

  Widget _confirmDetail(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 80,
            child: Text(
              '$label:',
              style: const TextStyle(fontFamily: 'Montserrat', fontWeight: FontWeight.w500, color: Color(0xFF6B6B6B)),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontFamily: 'Montserrat', fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  String _getTechnicianName(int? id) {
    if (id == null) return 'Not Assigned';
    final tech = _technicians.firstWhere(
      (t) => t['id'] == id,
      orElse: () => {'name': 'Unknown'},
    );
    return '${tech['name'] ?? 'Unknown'}';
  }

  Color _statusColor(EnquiryStatus status) {
    switch (status) {
      case EnquiryStatus.pending:
        return const Color(0xFFE08600);
      case EnquiryStatus.underReview:
        return const Color(0xFF1565C0);
      case EnquiryStatus.confirmed:
        return _green;
      case EnquiryStatus.completed:
        return _green;
      case EnquiryStatus.contacted:
        return const Color(0xFF6A1B9A);
      case EnquiryStatus.rejected:
        return _danger;
      case EnquiryStatus.cancelled:
        return const Color(0xFF6B6B6B);
    }
  }

  String _formatDate(DateTime? date) {
    if (date == null) return '-';
    final d = date.toLocal();
    final months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final day = d.day.toString();
    final month = months[d.month - 1];
    final year = d.year.toString();
    final hour = d.hour > 12 ? d.hour - 12 : (d.hour == 0 ? 12 : d.hour);
    final minute = d.minute.toString().padLeft(2, '0');
    final amPm = d.hour >= 12 ? 'PM' : 'AM';
    return '$day $month $year, $hour:$minute $amPm';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: const SizedBox(
          width: 400,
          height: 200,
          child: Center(child: CircularProgressIndicator(color: Color(0xFF106220))),
        ),
      );
    }
    final e = _e;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Container(
        width: 560,
        constraints: const BoxConstraints(maxHeight: 750),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.fromLTRB(24, 20, 16, 16),
              decoration: BoxDecoration(
                color: _green.withValues(alpha: 0.08),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: _green.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.contact_mail_outlined, color: _green, size: 26),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Enquiry #${e.tokenId}',
                              style: const TextStyle(
                                fontFamily: 'Montserrat',
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF14201A),
                              ),
                            ),
                            if (e.isConverted) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: _green.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.check_circle, color: _green, size: 14),
                                    SizedBox(width: 4),
                                    Text(
                                      'Task Created',
                                      style: TextStyle(
                                        fontFamily: 'Montserrat',
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: _green,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: e.requestType?.toLowerCase().contains('repair') == true
                                ? const Color(0xFF1565C0).withValues(alpha: 0.12)
                                : const Color(0xFF6A1B9A).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            e.requestType ?? '-',
                            style: TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: e.requestType?.toLowerCase().contains('repair') == true
                                  ? const Color(0xFF1565C0)
                                  : const Color(0xFF6A1B9A),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: Color(0xFF6B6B6B)),
                    tooltip: 'Close',
                  ),
                ],
              ),
            ),
            // Content
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Customer Info Section
                    _sectionHeader('Customer Information', Icons.person_outline),
                    const SizedBox(height: 12),
                    _infoCard([
                      _infoRow('Name', e.customerName, Icons.badge_outlined),
                      _infoRow('Phone', e.phone, Icons.phone_outlined),
                      _infoRow('Email', e.email ?? '-', Icons.email_outlined),
                    ]),
                    
                    const SizedBox(height: 20),
                    
                    // Service Details Section
                    _sectionHeader('Service Details', Icons.build_outlined),
                    const SizedBox(height: 12),
                    _infoCard([
                      _infoRow('Equipment', _cleanEquipmentName(e.equipment), Icons.precision_manufacturing_outlined),
                      _infoRow('Service', e.service ?? '-', Icons.home_repair_service_outlined),
                      if (e.problemDescription != null && e.problemDescription!.trim().isNotEmpty)
                        _infoRow('Problem', e.problemDescription!, Icons.report_problem_outlined),
                    ]),
                    
                    const SizedBox(height: 20),
                    
                    // Assign Technician Section
                    _sectionHeader('Assign Technician', Icons.engineering_outlined),
                    const SizedBox(height: 12),
                    _buildTechnicianSelector(),
                    
                    const SizedBox(height: 20),
                    
                    // Status & Date Section
                    _sectionHeader('Status & Timeline', Icons.schedule_outlined),
                    const SizedBox(height: 12),
                    _infoCard([
                      _statusRow(e.status),
                      _infoRow('Submitted', _formatDate(e.submissionDate), Icons.calendar_today_outlined),
                    ]),
                    
                    if (e.photos.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      _sectionHeader('Uploaded Photos', Icons.photo_library_outlined),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: e.photos.map((url) => _photoThumbnail(url)).toList(),
                      ),
                    ],
                    
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: _danger.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.error_outline, color: _danger, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Failed to refresh: $_error',
                                style: const TextStyle(
                                  fontFamily: 'Montserrat',
                                  fontSize: 12,
                                  color: _danger,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    
                    const SizedBox(height: 20),
                    
                    // Status Update Section
                    const Text(
                      'Update Status',
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF14201A),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        border: Border.all(color: const Color(0xFFE0E0E0)),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<EnquiryStatus>(
                          value: e.status,
                          isExpanded: true,
                          icon: _updating 
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: _green),
                                )
                              : const Icon(Icons.keyboard_arrow_down),
                          items: EnquiryStatus.values.map((s) => DropdownMenuItem(
                            value: s,
                            child: Row(
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: _statusColor(s),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  s.label,
                                  style: const TextStyle(
                                    fontFamily: 'Montserrat',
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),).toList(),
                          onChanged: _updating ? null : (s) {
                            if (s != null) _updateStatus(s);
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Footer Actions
            Container(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
              decoration: BoxDecoration(
                color: Colors.grey.shade50,
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
              ),
              child: Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _delete,
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('Delete'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _danger,
                      side: const BorderSide(color: _danger),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  // Create Task Button
                  ElevatedButton.icon(
                    onPressed: e.isConverted || _convertingToTask ? null : _convertToTask,
                    icon: _convertingToTask
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : Icon(
                            e.isConverted ? Icons.check_circle : Icons.add_task,
                            size: 18,
                          ),
                    label: Text(e.isConverted ? 'Task Created' : 'Create Task'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: e.isConverted ? Colors.grey : const Color(0xFF1565C0),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  const Spacer(),
                  ElevatedButton(
                    onPressed: () => Navigator.pop(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _green,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text(
                      'Close',
                      style: TextStyle(
                        fontFamily: 'Montserrat',
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _cleanEquipmentName(String? equipment) {
    if (equipment == null || equipment.isEmpty) return '-';
    // Remove "(id: xxx, name: ...)" pattern and extract just the name
    final regex = RegExp(r'\(id:\s*\d+,\s*name:\s*([^)]+)\)');
    final match = regex.firstMatch(equipment);
    if (match != null) {
      return match.group(1)?.trim() ?? equipment;
    }
    // Also handle "{id: xxx, name: ...}" pattern
    final regex2 = RegExp(r'\{id:\s*\d+,\s*name:\s*([^}]+)\}');
    final match2 = regex2.firstMatch(equipment);
    if (match2 != null) {
      return match2.group(1)?.trim() ?? equipment;
    }
    return equipment;
  }

  Widget _sectionHeader(String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 18, color: _green),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: Color(0xFF14201A),
          ),
        ),
      ],
    );
  }

  Widget _infoCard(List<Widget> children) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF8F9FA),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE8E8E8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  Widget _infoRow(String label, String value, IconData icon) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: const Color(0xFF6B6B6B)),
          const SizedBox(width: 10),
          SizedBox(
            width: 90,
            child: Text(
              label,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: Color(0xFF6B6B6B),
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFF14201A),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusRow(EnquiryStatus status) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          const Icon(Icons.flag_outlined, size: 16, color: Color(0xFF6B6B6B)),
          const SizedBox(width: 10),
          const SizedBox(
            width: 90,
            child: Text(
              'Status',
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: Color(0xFF6B6B6B),
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: _statusColor(status).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              status.label,
              style: TextStyle(
                fontFamily: 'Montserrat',
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: _statusColor(status),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _photoThumbnail(String url) {
    return Container(
      width: 60,
      height: 60,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE0E0E0)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: Image.network(
          url,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Container(
            color: Colors.grey.shade200,
            child: const Icon(Icons.broken_image, size: 24, color: Colors.grey),
          ),
        ),
      ),
    );
  }
}
