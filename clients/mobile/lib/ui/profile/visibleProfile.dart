import 'package:flutter/material.dart';

import '../../ViewModels/profile/visibleProfileViewModel.dart';
import '../../data/groups/groupRepository.dart';

class VisibleProfile extends StatefulWidget {
  const VisibleProfile({super.key, required this.repository});
  final GroupRepository repository;
  @override
  State<VisibleProfile> createState() => _VisibleProfileState();
}

class _VisibleProfileState extends State<VisibleProfile> {
  late final model = VisibleProfileViewModel(widget.repository)..load();
  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  Future<void> edit() async {
    var name = model.profile?['display_name'] as String? ?? '';
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Nombre visible en Core'),
        content: TextFormField(
          initialValue: name,
          autofocus: true,
          maxLength: 100,
          onChanged: (v) => name = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, name),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (result != null && mounted) await model.save(result);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final profile = model.profile;
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Perfil visible en Core',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Actualizar perfil visible',
                    onPressed: model.busy ? null : model.load,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              if (model.busy) const LinearProgressIndicator(),
              if (model.loaded && profile == null)
                const Text('Todavía no hay un perfil visible en Core.'),
              if (profile != null) ...[
                Text(
                  profile['display_name'] as String? ?? 'Sin nombre visible',
                ),
                if (profile['avatar_id'] case final String avatar)
                  Text('Avatar: $avatar'),
              ],
              if (model.error case final message?) Text(message),
              if (model.loaded)
                TextButton(
                  onPressed: model.busy ? null : edit,
                  child: const Text('Cambiar nombre visible'),
                ),
            ],
          ),
        ),
      );
    },
  );
}
