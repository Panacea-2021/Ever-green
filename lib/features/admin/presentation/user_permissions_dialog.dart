import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/admin_provider.dart';
import '../domain/models/permission_models.dart';

/// Dialog for managing a user's roles and direct permissions
class UserPermissionsDialog extends ConsumerStatefulWidget {
  final UserWithPermissions user;

  const UserPermissionsDialog({super.key, required this.user});

  @override
  ConsumerState<UserPermissionsDialog> createState() => _UserPermissionsDialogState();
}

class _UserPermissionsDialogState extends ConsumerState<UserPermissionsDialog>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: Container(
        width: 600,
        constraints: const BoxConstraints(maxHeight: 700),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    child: Text(
                      widget.user.name.isNotEmpty
                          ? widget.user.name[0].toUpperCase()
                          : '?',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.user.name,
                          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                color: Theme.of(context).colorScheme.onPrimaryContainer,
                              ),
                        ),
                        Text(
                          '${widget.user.accessLevelLabel} • ${widget.user.phone}',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: Theme.of(context).colorScheme.onPrimaryContainer,
                              ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            // Tabs
            TabBar(
              controller: _tabController,
              tabs: const [
                Tab(text: 'Roles'),
                Tab(text: 'Direct Permissions'),
              ],
            ),

            // Tab content
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _RolesTab(
                    user: widget.user,
                    isLoading: _isLoading,
                    onLoadingChanged: (loading) => setState(() => _isLoading = loading),
                  ),
                  _DirectPermissionsTab(
                    user: widget.user,
                    isLoading: _isLoading,
                    onLoadingChanged: (loading) => setState(() => _isLoading = loading),
                  ),
                ],
              ),
            ),

            // Footer
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: Theme.of(context).dividerColor),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RolesTab extends ConsumerWidget {
  final UserWithPermissions user;
  final bool isLoading;
  final ValueChanged<bool> onLoadingChanged;

  const _RolesTab({
    required this.user,
    required this.isLoading,
    required this.onLoadingChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rolesAsync = ref.watch(rolesProvider);
    final currentRoleCodes = user.additionalRoles.map((r) => r.code).toSet();

    return rolesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Error: $e')),
      data: (allRoles) {
        // Exclude system role that matches user's access_level
        final assignableRoles = allRoles.where((r) => r.isActive && !r.isSystem).toList();

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Current base role (read-only)
            Card(
              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.verified_user)),
                title: Text(user.accessLevelLabel),
                subtitle: const Text('Base system role (cannot be changed here)'),
                trailing: const Chip(
                  label: Text('System'),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
            const SizedBox(height: 16),

            Text(
              'Additional Roles',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Assign additional roles to extend this user\'s permissions',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),

            if (assignableRoles.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: Column(
                      children: [
                        Icon(
                          Icons.folder_open,
                          size: 48,
                          color: Theme.of(context).colorScheme.outline,
                        ),
                        const SizedBox(height: 8),
                        const Text('No custom roles available'),
                        const SizedBox(height: 4),
                        Text(
                          'Create custom roles in the Roles tab first',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              ...assignableRoles.map((role) {
                final isAssigned = currentRoleCodes.contains(role.code);
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: SwitchListTile(
                    title: Text(role.name),
                    subtitle: Text(role.description ?? 'No description'),
                    value: isAssigned,
                    onChanged: isLoading
                        ? null
                        : (value) => _toggleRole(context, ref, role, value),
                  ),
                );
              }),
          ],
        );
      },
    );
  }

  Future<void> _toggleRole(
    BuildContext context,
    WidgetRef ref,
    Role role,
    bool assign,
  ) async {
    onLoadingChanged(true);
    try {
      final actions = ref.read(adminActionsProvider);
      if (assign) {
        await actions.assignRole(user.id, role.id);
      } else {
        await actions.removeRole(user.id, role.id);
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              assign ? 'Role assigned successfully' : 'Role removed successfully',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    } finally {
      onLoadingChanged(false);
    }
  }
}

class _DirectPermissionsTab extends ConsumerWidget {
  final UserWithPermissions user;
  final bool isLoading;
  final ValueChanged<bool> onLoadingChanged;

  const _DirectPermissionsTab({
    required this.user,
    required this.isLoading,
    required this.onLoadingChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final permsByModule = ref.watch(permissionsByModuleProvider);

    return permsByModule.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Error: $e')),
      data: (grouped) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Direct Permission Overrides',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Grant or revoke specific permissions for this user, overriding their role-based permissions.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),

            // Current overrides
            if (user.directPermissions.isNotEmpty) ...[
              Card(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Current Overrides (${user.directPermissions.length})',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: user.directPermissions.map((dp) {
                          return Chip(
                            avatar: Icon(
                              dp.isGranted ? Icons.add_circle : Icons.remove_circle,
                              size: 16,
                              color: dp.isGranted ? Colors.green : Colors.red,
                            ),
                            label: Text(dp.permission.name),
                            labelStyle: Theme.of(context).textTheme.labelSmall,
                            visualDensity: VisualDensity.compact,
                            deleteIcon: const Icon(Icons.close, size: 14),
                            onDeleted: isLoading
                                ? null
                                : () => _removeOverride(context, ref, dp.permission),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],

            // All permissions by module
            ...grouped.entries.map((entry) {
              return _PermissionModuleCard(
                module: entry.key,
                permissions: entry.value,
                directPermissions: user.directPermissions,
                isLoading: isLoading,
                onGrant: (perm) => _grantPermission(context, ref, perm),
                onRevoke: (perm) => _revokePermission(context, ref, perm),
                onRemove: (perm) => _removeOverride(context, ref, perm),
              );
            }),
          ],
        );
      },
    );
  }

  Future<void> _grantPermission(
    BuildContext context,
    WidgetRef ref,
    Permission permission,
  ) async {
    onLoadingChanged(true);
    try {
      await ref.read(adminActionsProvider).grantPermission(user.id, permission.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Permission granted')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    } finally {
      onLoadingChanged(false);
    }
  }

  Future<void> _revokePermission(
    BuildContext context,
    WidgetRef ref,
    Permission permission,
  ) async {
    onLoadingChanged(true);
    try {
      await ref.read(adminActionsProvider).revokePermission(user.id, permission.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Permission revoked')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    } finally {
      onLoadingChanged(false);
    }
  }

  Future<void> _removeOverride(
    BuildContext context,
    WidgetRef ref,
    Permission permission,
  ) async {
    onLoadingChanged(true);
    try {
      await ref.read(adminActionsProvider).removePermissionOverride(user.id, permission.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Override removed')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    } finally {
      onLoadingChanged(false);
    }
  }
}

class _PermissionModuleCard extends StatelessWidget {
  final PermissionModule module;
  final List<Permission> permissions;
  final List<UserPermissionOverride> directPermissions;
  final bool isLoading;
  final ValueChanged<Permission> onGrant;
  final ValueChanged<Permission> onRevoke;
  final ValueChanged<Permission> onRemove;

  const _PermissionModuleCard({
    required this.module,
    required this.permissions,
    required this.directPermissions,
    required this.isLoading,
    required this.onGrant,
    required this.onRevoke,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        title: Text(module.label),
        subtitle: Text('${permissions.length} permissions'),
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              children: permissions.map((perm) {
                final override = directPermissions.firstWhere(
                  (dp) => dp.permission.code == perm.code,
                  orElse: () => UserPermissionOverride(
                    id: 0,
                    permission: perm,
                    isGranted: true,
                  ),
                );
                final hasOverride = directPermissions.any(
                  (dp) => dp.permission.code == perm.code,
                );

                return ListTile(
                  dense: true,
                  title: Text(perm.name),
                  subtitle: Text(perm.description ?? perm.code),
                  trailing: hasOverride
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Chip(
                              avatar: Icon(
                                override.isGranted
                                    ? Icons.check_circle
                                    : Icons.cancel,
                                size: 16,
                                color: override.isGranted
                                    ? Colors.green
                                    : Colors.red,
                              ),
                              label: Text(override.isGranted ? 'Granted' : 'Revoked'),
                              labelStyle: Theme.of(context).textTheme.labelSmall,
                              visualDensity: VisualDensity.compact,
                            ),
                            IconButton(
                              icon: const Icon(Icons.close, size: 18),
                              tooltip: 'Remove override',
                              onPressed: isLoading ? null : () => onRemove(perm),
                            ),
                          ],
                        )
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.add_circle_outline,
                                  color: Colors.green,),
                              tooltip: 'Grant',
                              onPressed: isLoading ? null : () => onGrant(perm),
                            ),
                            IconButton(
                              icon: const Icon(Icons.remove_circle_outline,
                                  color: Colors.red,),
                              tooltip: 'Revoke',
                              onPressed: isLoading ? null : () => onRevoke(perm),
                            ),
                          ],
                        ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}
