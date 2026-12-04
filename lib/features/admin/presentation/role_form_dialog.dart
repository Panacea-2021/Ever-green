import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/admin_provider.dart';
import '../domain/models/permission_models.dart';

/// Dialog for creating or editing a role
class RoleFormDialog extends ConsumerStatefulWidget {
  final Role? role;

  const RoleFormDialog({super.key, this.role});

  @override
  ConsumerState<RoleFormDialog> createState() => _RoleFormDialogState();
}

class _RoleFormDialogState extends ConsumerState<RoleFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _codeController;
  late TextEditingController _descriptionController;
  
  Set<int> _selectedPermissionIds = {};
  bool _isLoading = false;
  bool _isActive = true;

  bool get isEditing => widget.role != null;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.role?.name ?? '');
    _codeController = TextEditingController(text: widget.role?.code ?? '');
    _descriptionController = TextEditingController(text: widget.role?.description ?? '');
    _selectedPermissionIds = widget.role?.permissions.map((p) => p.id).toSet() ?? {};
    _isActive = widget.role?.isActive ?? true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _codeController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final permissionsByModule = ref.watch(permissionsByModuleProvider);

    return Dialog(
      child: Container(
        width: 600,
        constraints: const BoxConstraints(maxHeight: 700),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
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
                    Icon(
                      isEditing ? Icons.edit : Icons.add,
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      isEditing ? 'Edit Role' : 'Create Role',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            color: Theme.of(context).colorScheme.onPrimaryContainer,
                          ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),

              // Form Fields
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Name field
                      TextFormField(
                        controller: _nameController,
                        decoration: const InputDecoration(
                          labelText: 'Role Name *',
                          hintText: 'e.g., Field Supervisor',
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Please enter a role name';
                          }
                          return null;
                        },
                        onChanged: (_) {
                          if (!isEditing) {
                            // Auto-generate code from name
                            final code = _nameController.text
                                .toLowerCase()
                                .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
                                .replaceAll(RegExp(r'^_|_$'), '');
                            _codeController.text = code;
                          }
                        },
                      ),
                      const SizedBox(height: 16),

                      // Code field (only for new roles)
                      if (!isEditing)
                        TextFormField(
                          controller: _codeController,
                          decoration: const InputDecoration(
                            labelText: 'Role Code *',
                            hintText: 'e.g., field_supervisor',
                            helperText: 'Unique identifier (auto-generated from name)',
                            border: OutlineInputBorder(),
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return 'Please enter a role code';
                            }
                            if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(value)) {
                              return 'Code must start with a letter and contain only lowercase letters, numbers, and underscores';
                            }
                            return null;
                          },
                        ),
                      if (!isEditing) const SizedBox(height: 16),

                      // Description field
                      TextFormField(
                        controller: _descriptionController,
                        decoration: const InputDecoration(
                          labelText: 'Description',
                          hintText: 'Brief description of this role',
                          border: OutlineInputBorder(),
                        ),
                        maxLines: 2,
                      ),
                      const SizedBox(height: 16),

                      // Active toggle (only for editing)
                      if (isEditing)
                        SwitchListTile(
                          title: const Text('Active'),
                          subtitle: const Text('Inactive roles cannot be assigned to users'),
                          value: _isActive,
                          onChanged: (value) => setState(() => _isActive = value),
                        ),
                      if (isEditing) const SizedBox(height: 16),

                      // Permissions section
                      Text(
                        'Permissions',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Select the permissions this role should have',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 16),

                      // Permissions by module
                      permissionsByModule.when(
                        loading: () => const Center(child: CircularProgressIndicator()),
                        error: (e, _) => Text('Error loading permissions: $e'),
                        data: (grouped) => Column(
                          children: grouped.entries.map((entry) {
                            return _PermissionModuleSection(
                              module: entry.key,
                              permissions: entry.value,
                              selectedIds: _selectedPermissionIds,
                              onChanged: (ids) {
                                setState(() => _selectedPermissionIds = ids);
                              },
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Actions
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
                      onPressed: _isLoading ? null : () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _isLoading ? null : _submit,
                      child: _isLoading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(isEditing ? 'Save' : 'Create'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final actions = ref.read(adminActionsProvider);
      
      if (isEditing) {
        await actions.updateRole(
          roleId: widget.role!.id,
          name: _nameController.text.trim(),
          description: _descriptionController.text.trim().isEmpty
              ? null
              : _descriptionController.text.trim(),
          permissionIds: widget.role!.isSystem ? null : _selectedPermissionIds.toList(),
          isActive: _isActive,
        );
      } else {
        await actions.createRole(
          code: _codeController.text.trim(),
          name: _nameController.text.trim(),
          description: _descriptionController.text.trim().isEmpty
              ? null
              : _descriptionController.text.trim(),
          permissionIds: _selectedPermissionIds.toList(),
        );
      }

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isEditing ? 'Role updated successfully' : 'Role created successfully'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }
}

class _PermissionModuleSection extends StatelessWidget {
  final PermissionModule module;
  final List<Permission> permissions;
  final Set<int> selectedIds;
  final ValueChanged<Set<int>> onChanged;

  const _PermissionModuleSection({
    required this.module,
    required this.permissions,
    required this.selectedIds,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final moduleSelected = permissions.where((p) => selectedIds.contains(p.id)).length;
    final allSelected = moduleSelected == permissions.length;
    final someSelected = moduleSelected > 0 && !allSelected;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        leading: Checkbox(
          value: allSelected ? true : (someSelected ? null : false),
          tristate: true,
          onChanged: (value) {
            final newIds = Set<int>.from(selectedIds);
            if (value == true) {
              newIds.addAll(permissions.map((p) => p.id));
            } else {
              newIds.removeAll(permissions.map((p) => p.id));
            }
            onChanged(newIds);
          },
        ),
        title: Text(module.label),
        subtitle: Text('$moduleSelected / ${permissions.length} selected'),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: permissions.map((perm) {
                final isSelected = selectedIds.contains(perm.id);
                return FilterChip(
                  label: Text(perm.name),
                  selected: isSelected,
                  onSelected: (selected) {
                    final newIds = Set<int>.from(selectedIds);
                    if (selected) {
                      newIds.add(perm.id);
                    } else {
                      newIds.remove(perm.id);
                    }
                    onChanged(newIds);
                  },
                  tooltip: perm.description,
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}
