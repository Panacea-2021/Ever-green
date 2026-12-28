import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/admin_provider.dart';
import '../domain/models/permission_models.dart';
import 'user_permissions_dialog.dart';

/// Tab for managing user permissions
class UsersPermissionsTab extends ConsumerStatefulWidget {
  const UsersPermissionsTab({super.key});

  @override
  ConsumerState<UsersPermissionsTab> createState() => _UsersPermissionsTabState();
}

class _UsersPermissionsTabState extends ConsumerState<UsersPermissionsTab> {
  String _searchQuery = '';
  String? _filterAccessLevel;

  @override
  Widget build(BuildContext context) {
    final usersAsync = ref.watch(usersWithPermissionsProvider);

    return Column(
      children: [
        // Search and filter bar
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    hintText: 'Search users...',
                    prefixIcon: const Icon(Icons.search),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  onChanged: (value) => setState(() => _searchQuery = value),
                ),
              ),
              const SizedBox(width: 16),
              DropdownButton<String?>(
                value: _filterAccessLevel,
                hint: const Text('All Roles'),
                items: const [
                  DropdownMenuItem(value: null, child: Text('All Roles')),
                  DropdownMenuItem(value: 'eg_super_admin', child: Text('Super Admin')),
                  DropdownMenuItem(value: 'eg_admin', child: Text('Admin')),
                  DropdownMenuItem(value: 'technician', child: Text('Technician')),
                  DropdownMenuItem(value: 'client_admin', child: Text('Company Manager')),
                  DropdownMenuItem(value: 'client', child: Text('Client')),
                ],
                onChanged: (value) => setState(() => _filterAccessLevel = value),
              ),
            ],
          ),
        ),

        // Users list
        Expanded(
          child: usersAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.error_outline, size: 48, color: Theme.of(context).colorScheme.error),
                  const SizedBox(height: 16),
                  Text('Error: $error'),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () => ref.invalidate(usersWithPermissionsProvider),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
            data: (users) {
              // Filter users
              final filteredUsers = users.where((u) {
                if (_searchQuery.isNotEmpty) {
                  final query = _searchQuery.toLowerCase();
                  if (!u.name.toLowerCase().contains(query) &&
                      !u.phone.toLowerCase().contains(query) &&
                      !(u.email?.toLowerCase().contains(query) ?? false)) {
                    return false;
                  }
                }
                if (_filterAccessLevel != null && u.accessLevel != _filterAccessLevel) {
                  return false;
                }
                return true;
              }).toList();

              if (filteredUsers.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.person_search,
                        size: 64,
                        color: Theme.of(context).colorScheme.outline,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        _searchQuery.isNotEmpty || _filterAccessLevel != null
                            ? 'No users match your filters'
                            : 'No users found',
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ],
                  ),
                );
              }

              return ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: filteredUsers.length,
                itemBuilder: (context, index) {
                  final user = filteredUsers[index];
                  return _UserPermissionCard(user: user);
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _UserPermissionCard extends ConsumerWidget {
  final UserWithPermissions user;

  const _UserPermissionCard({required this.user});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasDirectPerms = user.directPermissions.isNotEmpty;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: Theme.of(context).colorScheme.primaryContainer,
          child: Text(
            user.name.isNotEmpty ? user.name[0].toUpperCase() : '?',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onPrimaryContainer,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        title: Text(user.name),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(user.phone),
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                // Base role chip
                Chip(
                  label: Text(user.accessLevelLabel),
                  labelStyle: Theme.of(context).textTheme.labelSmall,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                ),
                // Additional roles
                ...user.additionalRoles.map((role) => Chip(
                      label: Text(role.name),
                      labelStyle: Theme.of(context).textTheme.labelSmall,
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
                    ),),
                // Direct permissions indicator
                if (hasDirectPerms)
                  Chip(
                    avatar: Icon(
                      Icons.tune,
                      size: 14,
                      color: Theme.of(context).colorScheme.onTertiaryContainer,
                    ),
                    label: Text('${user.directPermissions.length} custom'),
                    labelStyle: Theme.of(context).textTheme.labelSmall,
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    backgroundColor: Theme.of(context).colorScheme.tertiaryContainer,
                  ),
              ],
            ),
          ],
        ),
        isThreeLine: true,
        trailing: IconButton(
          icon: const Icon(Icons.settings),
          tooltip: 'Manage Permissions',
          onPressed: () => _showPermissionsDialog(context, user),
        ),
        onTap: () => _showPermissionsDialog(context, user),
      ),
    );
  }

  void _showPermissionsDialog(BuildContext context, UserWithPermissions user) {
    showDialog(
      context: context,
      builder: (context) => UserPermissionsDialog(user: user),
    );
  }
}
