import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/admin_provider.dart';
import 'roles_tab.dart';
import 'users_permissions_tab.dart';
import 'permissions_tab.dart';

/// Main admin management screen with tabs for roles, users, and permissions
class AdminScreen extends ConsumerStatefulWidget {
  const AdminScreen({super.key});

  @override
  ConsumerState<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends ConsumerState<AdminScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canManageRoles = ref.watch(canManageRolesProvider);
    final canAssignPermissions = ref.watch(canAssignPermissionsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin Management'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(icon: Icon(Icons.shield_outlined), text: 'Roles'),
            Tab(icon: Icon(Icons.people_outline), text: 'User Permissions'),
            Tab(icon: Icon(Icons.lock_outline), text: 'All Permissions'),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: () => ref.read(adminActionsProvider).refresh(),
          ),
        ],
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          // Roles Tab
          if (canManageRoles)
            const RolesTab()
          else
            const _NoAccessWidget(message: 'You do not have permission to manage roles'),

          // User Permissions Tab
          if (canAssignPermissions)
            const UsersPermissionsTab()
          else
            const _NoAccessWidget(message: 'You do not have permission to manage user permissions'),

          // All Permissions Tab (read-only view)
          const PermissionsTab(),
        ],
      ),
    );
  }
}

class _NoAccessWidget extends StatelessWidget {
  final String message;

  const _NoAccessWidget({required this.message});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.lock_outline,
            size: 64,
            color: Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(height: 16),
          Text(
            message,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: Theme.of(context).colorScheme.outline,
                ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
