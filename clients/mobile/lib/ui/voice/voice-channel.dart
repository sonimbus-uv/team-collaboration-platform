import 'package:flutter/material.dart';

import '../../ViewModels/voice/voiceChannelViewModel.dart';
import '../../data/groups/groupRepository.dart';
import '../../data/voice/voiceRepository.dart';
import '../profile/profile_avatar.dart';
import '../groups/channel_details.dart';

class VoiceChannelView extends StatefulWidget {
  const VoiceChannelView({
    super.key,
    required this.repository,
    required this.channelId,
    required this.channelName,
    this.loadAvatars,
    this.channelDescription = '',
    this.saveDetails,
  });
  final VoiceRepository repository;
  final String channelId;
  final String channelName;
  final String channelDescription;
  final SaveChannelDetails? saveDetails;
  final GroupAvatarLoader? loadAvatars;
  @override
  State<VoiceChannelView> createState() => _VoiceChannelViewState();
}

class _VoiceChannelViewState extends State<VoiceChannelView> {
  late final model = VoiceChannelViewModel(widget.repository, widget.channelId);
  late final _avatars = widget.loadAvatars?.call();
  String? _channelName, _channelDescription;

  Future<void> _showDetails() async {
    final details = await showChannelDetails(
      context,
      _channelName ?? widget.channelName,
      _channelDescription ?? widget.channelDescription,
      widget.saveDetails,
    );
    if (details != null && mounted)
      setState(() {
        _channelName = details.name;
        _channelDescription = details.description;
      });
  }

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
        appBar: AppBar(
          title: ChannelDetailsTitle(
            name: _channelName ?? widget.channelName,
            onTap: _showDetails,
          ),
          actions: [
            IconButton(
              onPressed: _showDetails,
              tooltip: 'Información del canal',
              icon: Icon(
                Icons.info_outline,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ],
        ),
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
                child: FutureBuilder<Map<String, String>>(
                  future: _avatars,
                  builder: (context, avatars) => ListView(
                    children: [
                      for (final person in participants)
                        ListTile(
                          leading: ProfileAvatar(
                            avatarId: avatars.data?[person.id],
                            name: person.name,
                            highlighted: person.local,
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                person.mic ? Icons.mic : Icons.mic_off,
                                semanticLabel: person.mic
                                    ? 'Micrófono activo'
                                    : 'Micrófono silenciado',
                              ),
                              if (person.camera)
                                const Icon(
                                  Icons.videocam,
                                  semanticLabel: 'Cámara activa',
                                ),
                            ],
                          ),
                          title: Text(
                            person.local ? '${person.name} (tú)' : person.name,
                          ),
                        ),
                    ],
                  ),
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
