import 'package:flutter/material.dart';

import '../../ViewModels/notifications/notificationsViewModel.dart';
import '../../data/core/userChannelRepository.dart';
import '../../data/groups/groupRepository.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({
    super.key,
    required this.repository,
    required this.events,
  });
  final Stream<UserChannelEvent> events;
  final GroupRepository repository;
  @override
  State<NotificationsScreen> createState() => _NotificationsState();
}

class _NotificationsState extends State<NotificationsScreen> {
  late final model = NotificationsViewModel(
    widget.repository,
    events: widget.events,
  )..load();
  static const labels = {
    'task.assigned': 'Te asignaron una tarea',
    'message.reply': 'Respondieron a tu mensaje',
    'role.changed': 'Cambió tu rol',
    'moderation.applied': 'Acción de moderación',
    'voice.activity': 'Actividad en un canal de voz',
  };
  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) => Scaffold(
      appBar: AppBar(
        title: const Text('Notificaciones'),
        actions: [
          IconButton(
            tooltip: 'Actualizar bandeja',
            onPressed: model.busy ? null : () => model.load(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Todas')),
              ButtonSegment(value: true, label: Text('No leídas')),
            ],
            selected: {model.unread},
            onSelectionChanged: model.busy
                ? null
                : (v) => model.load(filter: v.single),
          ),
          if (model.loaded)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Sin leer: ${model.unreadCount}'),
              subtitle: Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: model.busy || model.unreadCount == 0
                      ? null
                      : model.readAll,
                  child: const Text('Marcar todas como leídas'),
                ),
              ),
            ),
          if (model.busy) const LinearProgressIndicator(),
          if (model.error case final message?) Text(message),
          if (model.loaded && model.items.isEmpty)
            Text(
              model.unread
                  ? 'No tienes notificaciones sin leer.'
                  : 'Tu bandeja está vacía.',
            ),
          for (final row in model.items) _notice(context, row),
          if (model.cursor != null)
            TextButton(
              onPressed: model.busy ? null : model.more,
              child: const Text('Cargar anteriores'),
            ),
        ],
      ),
    ),
  );
  Widget _notice(BuildContext context, Map<String, dynamic> row) {
    final unread = row['read_at'] == null;
    final time = DateTime.tryParse(row['created_at'] as String? ?? '')
        ?.toLocal();
    final locale = MaterialLocalizations.of(context);
    return ListTile(
      leading: Icon(
        unread ? Icons.mark_email_unread_outlined : Icons.drafts_outlined,
      ),
      title: Text(
        labels[row['type']] ?? 'Notificación',
        style: TextStyle(fontWeight: unread ? FontWeight.bold : null),
      ),
      subtitle: Text(
        [
          unread ? 'Sin leer' : 'Leída',
          if (time != null) locale.formatShortDate(time),
          if (time != null) TimeOfDay.fromDateTime(time).format(context),
        ].join(' · '),
      ),
      trailing: unread
          ? IconButton(
              tooltip: 'Marcar como leída',
              onPressed: model.busy ? null : () => model.read(row['id']),
              icon: const Icon(Icons.done),
            )
          : null,
    );
  }
}
