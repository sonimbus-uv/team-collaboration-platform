import '../../utilities/app_errors.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/groups/groupRepository.dart';
import '../../ViewModels/groups/invitationPanelViewModel.dart';

class InviteCodeDialog extends StatefulWidget {
  const InviteCodeDialog({
    super.key,
    required this.repository,
    required this.groupId,
  });

  final GroupRepository repository;
  final String groupId;

  @override
  State<InviteCodeDialog> createState() => _InviteCodeDialogState();
}

class _InviteCodeDialogState extends State<InviteCodeDialog> {
  late final _model = InvitationPanelViewModel(
    widget.repository,
    widget.groupId,
  )..create();
  String? _copyFeedback;

  Future<void> _copy(String code) async {
    String feedback;
    try {
      await Clipboard.setData(ClipboardData(text: code));
      feedback = 'Código copiado.';
    } on PlatformException catch (failure, stack) {
      feedback = AppErrors.message(
        'invitations.copy',
        failure,
        stack,
        'No se pudo copiar el código.',
      );
    } on MissingPluginException catch (failure, stack) {
      AppErrors.record('invitations.copy', failure, stack);
      feedback = 'El portapapeles no está disponible en este dispositivo.';
    }
    if (mounted) setState(() => _copyFeedback = feedback);
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _model,
    builder: (context, _) {
      final code = _model.generatedCode;
      return AlertDialog(
        title: const Text('Invitar al grupo'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_model.busy)
              const LinearProgressIndicator()
            else if (_model.error case final error?)
              Text(error)
            else if (code != null) ...[
              const Text(
                'Comparte el código con quien quieras invitar. No caduca ni tiene límite de usos.',
              ),
              const SizedBox(height: 12),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onLongPress: () => _copy(code),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    code,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              Semantics(
                liveRegion: true,
                child: Text(
                  _copyFeedback ?? 'Mantén presionado el código para copiarlo.',
                ),
              ),
            ],
          ],
        ),
        actions: [
          if (_model.error != null)
            TextButton(
              onPressed: _model.create,
              child: const Text('Reintentar'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Listo'),
          ),
        ],
      );
    },
  );
}
