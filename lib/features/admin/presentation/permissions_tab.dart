import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/admin_provider.dart';
import '../domain/models/permission_models.dart';

/// Tab showing all available permissions (read-only view)
class PermissionsTab extends ConsumerWidget {
  const PermissionsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final permsByModule = ref.watch(permissionsByModuleProvider);

    return permsByModule.when(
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
              onPressed: () => ref.invalidate(permissionsByModuleProvider),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
      data: (grouped) {
        final totalPerms = grouped.values.fold<int>(0, (sum, list) => sum + list.length);

        return Column(
          children: [
            // Stats bar
            Container(
              padding: const EdgeInsets.all(16),
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Row(
                children: [
                  _StatCard(
                    icon: Icons.lock,
                    label: 'Total Permissions',
                    value: '$totalPerms',
                  ),
                  const SizedBox(width: 16),
                  _StatCard(
                    icon: Icons.category,
                    label: 'Modules',
                    value: '${grouped.length}',
                  ),
                ],
              ),
            ),

            // Permissions list
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: grouped.length,
                itemBuilder: (context, index) {
                  final entry = grouped.entries.elementAt(index);
                  return _ModulePermissionsCard(
                    module: entry.key,
                    permissions: entry.value,
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _StatCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _StatCard({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Row(
          children: [
            Icon(icon, size: 32, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 16),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                Text(
                  label,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ModulePermissionsCard extends StatelessWidget {
  final PermissionModule module;
  final List<Permission> permissions;

  const _ModulePermissionsCard({
    required this.module,
    required this.permissions,
  });

  @override
  Widget build(BuildContext context) {
    // Group by action
    final byAction = <PermissionAction, List<Permission>>{};
    for (final perm in permissions) {
      byAction.putIfAbsent(perm.action, () => []).add(perm);
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        leading: CircleAvatar(
          backgroundColor: Theme.of(context).colorScheme.primaryContainer,
          child: Icon(
            _moduleIcon(module),
            color: Theme.of(context).colorScheme.onPrimaryContainer,
          ),
        ),
        title: Text(
          module.label,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text('${permissions.length} permissions'),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: byAction.entries.map((entry) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Icon(
                            _actionIcon(entry.key),
                            size: 16,
                            color: Theme.of(context).colorScheme.secondary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            entry.key.label,
                            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                  color: Theme.of(context).colorScheme.secondary,
                                ),
                          ),
                        ],
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: entry.value.map((perm) {
                        return Tooltip(
                          message: perm.description ?? perm.code,
                          child: Chip(
                            label: Text(perm.name),
                            labelStyle: Theme.of(context).textTheme.bodySmall,
                            visualDensity: VisualDensity.compact,
                          ),
                        );
                      }).toList(),
                    ),
                    const Divider(),
                  ],
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  IconData _moduleIcon(PermissionModule module) {
    switch (module) {
      case PermissionModule.dashboard:
        return Icons.dashboard;
      case PermissionModule.users:
        return Icons.people;
      case PermissionModule.companies:
        return Icons.business;
      case PermissionModule.equipment:
        return Icons.build;
      case PermissionModule.tasks:
        return Icons.task;
      case PermissionModule.reports:
        return Icons.assessment;
      case PermissionModule.announcements:
        return Icons.campaign;
      case PermissionModule.settings:
        return Icons.settings;
      case PermissionModule.audit:
        return Icons.history;
      case PermissionModule.admin:
        return Icons.admin_panel_settings;
    }
  }

  IconData _actionIcon(PermissionAction action) {
    switch (action) {
      case PermissionAction.view:
        return Icons.visibility;
      case PermissionAction.create:
        return Icons.add;
      case PermissionAction.update:
        return Icons.edit;
      case PermissionAction.delete:
        return Icons.delete;
      case PermissionAction.assign:
        return Icons.person_add;
      case PermissionAction.approve:
        return Icons.check_circle;
      case PermissionAction.export:
        return Icons.download;
    }
  }
}
