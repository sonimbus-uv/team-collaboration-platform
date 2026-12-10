import 'package:flutter/material.dart';

import '../../ViewModels/voice/voiceChannelViewModel.dart';
import '../../data/voice/voiceRepository.dart';

class VoiceChannelView extends StatefulWidget {
  const VoiceChannelView({
    super.key,
    required this.repository,
    required this.channelId,
    required this.channelName,
  });
  final VoiceRepository repository;
  final String channelId;
  final String channelName;
  @override
  State<VoiceChannelView> createState() => _VoiceChannelViewState();
}

class _VoiceChannelViewState extends State<VoiceChannelView> {
  late final model = VoiceChannelViewModel(widget.repository, widget.channelId);
  @override
  void initState() {
    super.initState();
    model.join();
  }

  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final participants = model.participants;
      return Scaffold(
        appBar: AppBar(title: Text(widget.channelName)),
        body: SafeArea(
          child: Column(
            children: [
              if (model.joining || model.reconnecting)
                const LinearProgressIndicator(),
              if (model.error case final message?)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(message),
                ),
              if (model.connected)
                ListTile(title: Text('Participantes (${participants.length})')),
              Expanded(
                child: ListView(
                  children: [
                    for (final person in participants)
                      ListTile(
                        leading: Icon(
                          person.mic ? Icons.mic : Icons.mic_off,
                          semanticLabel: person.mic
                              ? 'Micrófono activo'
                              : 'Micrófono silenciado',
                        ),
                        trailing: person.camera
                            ? const Icon(
                                Icons.videocam,
                                semanticLabel: 'Cámara activa',
                              )
                            : null,
                        title: Text(
                          person.local ? '${person.name} (tú)' : person.name,
                        ),
                      ),
                  ],
                ),
              ),
              if (model.connected)
                FilledButton.icon(
                  onPressed: model.switchingMic
                      ? null
                      : () => model.setMicrophone(!model.microphone),
                  icon: Icon(model.microphone ? Icons.mic : Icons.mic_off),
                  label: Text(
                    model.microphone
                        ? 'Silenciar micrófono'
                        : 'Activar micrófono',
                  ),
                )
              else if (!model.joining && !model.reconnecting)
                FilledButton(
                  onPressed: model.join,
                  child: const Text('Volver a conectar'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Salir del canal'),
              ),
            ],
          ),
        ),
      );
    },
  );
}
