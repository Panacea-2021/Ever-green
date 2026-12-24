import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/providers/auth_state_provider.dart';
import '../../auth/domain/models/user_model.dart';
import '../data/admin_provider.dart';
import '../domain/models/permission_models.dart';
import 'role_form_dialog.dart';

/// Tab for managing roles
class RolesTab extends ConsumerWidget {
  const RolesTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rolesAsync = ref.watch(rolesProvider);
    final canCreate = ref.watch(hasPermissionProvider('admin.roles.create'));

    return rolesAsync.when(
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
              onPressed: () => ref.invalidate(rolesProvider),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
      data: (roles) {
        final systemRoles = roles.where((r) => r.isSystem).toList();
        final customRoles = roles.where((r) => !r.isSystem).toList();

        return Column(
          children: [
            if (canCreate)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    FilledButton.icon(
                      onPressed: () => _showCreateRoleDialog(context, ref),
                      icon: const Icon(Icons.add),
                      label: const Text('Create Role'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  // System Roles Section
                  _buildSectionHeader(context, 'System Roles', Icons.verified_user),
                  const SizedBox(height: 8),
                  ...systemRoles.map((role) => _RoleCard(role: role, isSystem: true)),
                  
                  const SizedBox(height: 24),
                  
                  // Custom Roles Section
                  _buildSectionHeader(context, 'Custom Roles', Icons.person_add),
                  const SizedBox(height: 8),
                  if (customRoles.isEmpty)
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
                              Text(
                                'No custom roles yet',
                                style: Theme.of(context).textTheme.bodyLarge,
                              ),
                              if (canCreate) ...[
                                const SizedBox(height: 8),
                                TextButton(
                                  onPressed: () => _showCreateRoleDialog(context, ref),
                                  child: const Text('Create your first custom role'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    ...customRoles.map((role) => _RoleCard(role: role, isSystem: false)),
                  
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSectionHeader(BuildContext context, String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 8),
        Text(
          title,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
        ),
      ],
    );
  }

  void _showCreateRoleDialog(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (context) => const RoleFormDialog(),
    );
  }
}

class _RoleCard extends ConsumerWidget {
  final Role role;
  final bool isSystem;

  const _RoleCard({required this.role, required this.isSystem});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canUpdate = ref.watch(hasPermissionProvider('admin.roles.update'));
    final canDelete =
        ref.watch(currentUserRoleProvider) == UserRole.superAdmin &&
            ref.watch(hasPermissionProvider('admin.roles.delete'));

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        leading: CircleAvatar(
          backgroundColor: isSystem
              ? Theme.of(context).colorScheme.primaryContainer
              : Theme.of(context).colorScheme.secondaryContainer,
          child: Icon(
            isSystem ? Icons.verified_user : Icons.person,
            color: isSystem
                ? Theme.of(context).colorScheme.onPrimaryContainer
                : Theme.of(context).colorScheme.onSecondaryContainer,
          ),
        ),
        title: Row(
          children: [
            Text(role.name),
            const SizedBox(width: 8),
            if (isSystem)
              Chip(
                label: const Text('System'),
                labelStyle: Theme.of(context).textTheme.labelSmall,
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
              ),
            if (!role.isActive)
              Chip(
                label: const Text('Inactive'),
                labelStyle: Theme.of(context).textTheme.labelSmall,
                backgroundColor: Theme.of(context).colorScheme.errorContainer,
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        subtitle: Text(
          role.description ?? 'No description',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Chip(
              avatar: const Icon(Icons.people, size: 16),
              label: Text('${role.userCount}'),
              visualDensity: VisualDensity.compact,
            ),
            if (!isSystem && canUpdate)
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                tooltip: 'Edit',
                onPressed: () => _showEditDialog(context, ref),
              ),
            if (!isSystem && canDelete)
              IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Delete',
                onPressed: () => _confirmDelete(context, ref),
              ),
          ],
        ),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Permissions (${role.permissions.length})',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                if (role.permissions.isEmpty)
                  Text(
                    'No permissions assigned',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.outline,
                        ),
                  )
                else
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: role.permissions
                        .map((p) => Chip(
                              label: Text(p.name),
                              labelStyle: Theme.of(context).textTheme.labelSmall,
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                            ),)
                        .toList(),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showEditDialog(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (context) => RoleFormDialog(role: role),
    );
  }

  void _confirmDelete(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Role'),
        content: Text('Are you sure you want to delete the role "${role.name}"? '
            'This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () async {
              Navigator.pop(context);
              try {
                await ref.read(adminActionsProvider).deleteRole(role.id);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Role deleted successfully')),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Error: $e')),
                  );
                }
              }
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}
