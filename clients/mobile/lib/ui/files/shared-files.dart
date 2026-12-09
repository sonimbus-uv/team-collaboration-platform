import 'dart:async';

import 'package:flutter/material.dart';

import '../../ViewModels/files/sharedFilesViewModel.dart';
import '../../data/files/channel_files_api.dart';
import '../text/text-channel.dart';

class SharedFilesScreen extends StatefulWidget {
  const SharedFilesScreen({
    super.key,
    required this.api,
    required this.groupId,
    required this.channels,
  });

  final ChannelFilesApi api;
  final String? groupId;
  final List<Map<String, dynamic>> channels;

  @override
  State<SharedFilesScreen> createState() => _SharedFilesScreenState();
}

class _SharedFilesScreenState extends State<SharedFilesScreen> {
  late SharedFilesViewModel _model;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  void _bind() {
    _model = SharedFilesViewModel(
      widget.api,
      groupId: widget.groupId,
      channels: widget.channels,
    )..addListener(_refresh);
    unawaited(_model.load(reset: true, notifyBeforeFetch: false));
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant SharedFilesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.api != widget.api) {
      _model.dispose();
      _bind();
    } else if (oldWidget.groupId != widget.groupId ||
        oldWidget.channels != widget.channels) {
      _model.updateContext(groupId: widget.groupId, channels: widget.channels);
    }
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  Future<void> _selectDates() async {
    final selection = await showDateRangePicker(
      context: context,
      initialDateRange: _model.dates,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (mounted && selection != null) {
      await _model.selectDates(selection);
    }
  }

  Future<void> _open(Map<String, dynamic> entry) async {
    final filename = entry['filename'] as String;
    final fileId = entry['file_id'] as String;
    final channelId = entry['channel_id'] as String;
    final mediaType = entry['media_type'] as String;
    final image = mediaType.startsWith('image/')
        ? _model.fetchPreview(fileId)
        : null;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(filename),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${entry['size_bytes']} bytes · ${entry['shared_at']}'),
            Text('Compartido por ${entry['author_name'] ?? 'Usuario'}'),
            if (image != null)
              FutureBuilder<SelectedFile>(
                future: image,
                builder: (context, snapshot) {
                  if (snapshot.hasData) {
                    return Image.memory(
                      snapshot.data!.bytes,
                      height: 180,
                      cacheWidth: 720,
                    );
                  }
                  if (snapshot.hasError) {
                    return const Text('Vista previa no disponible.');
                  }
                  return const LinearProgressIndicator();
                },
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => TextChannelView(
                    api: widget.api,
                    channelId: channelId,
                    channelName: _model.channelName(channelId),
                    aroundMessageId: entry['message_id'] as String,
                  ),
                ),
              );
            },
            child: const Text('Ir al mensaje'),
          ),
          TextButton(
            onPressed: () async {
              final failure = await _model.downloadAndSave(fileId);
              if (mounted && failure != null) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(failure)));
              }
            },
            child: const Text('Descargar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_model.groupId == null) {
      return const Center(
        child: Text('Selecciona un grupo para ver sus archivos.'),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: 12,
            children: [
              DropdownButton<String?>(
                value: _model.channelId,
                onChanged: _model.selectChannel,
                items: [
                  const DropdownMenuItem(
                    value: null,
                    child: Text('Todos los canales'),
                  ),
                  for (final channel in _model.textChannels)
                    DropdownMenuItem(
                      value: channel['id'] as String,
                      child: Text('# ${channel['name']}'),
                    ),
                ],
              ),
              DropdownButton<String?>(
                value: _model.mediaType,
                onChanged: _model.selectMediaType,
                items: const [
                  DropdownMenuItem(value: null, child: Text('Todos los tipos')),
                  DropdownMenuItem(value: 'image/png', child: Text('PNG')),
                  DropdownMenuItem(value: 'image/jpeg', child: Text('JPEG')),
                  DropdownMenuItem(value: 'image/webp', child: Text('WebP')),
                  DropdownMenuItem(
                    value: 'application/pdf',
                    child: Text('PDF'),
                  ),
                  DropdownMenuItem(value: 'text/csv', child: Text('CSV')),
                  DropdownMenuItem(value: 'text/plain', child: Text('TXT')),
                  DropdownMenuItem(
                    value: 'application/zip',
                    child: Text('ZIP'),
                  ),
                ],
              ),
              TextButton(
                onPressed: _selectDates,
                child: Text(
                  _model.dates == null ? 'Elegir fechas' : 'Cambiar fechas',
                ),
              ),
              if (_model.dates != null)
                TextButton(
                  onPressed: _model.clearDates,
                  child: const Text('Quitar fechas'),
                ),
            ],
          ),
        ),
        if (_model.loading) const LinearProgressIndicator(),
        if (_model.error case final error?)
          TextButton(onPressed: _model.retry, child: Text('$error Reintentar')),
        if (_model.isEmptyState)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Text('No hay archivos compartidos.'),
          ),
        Expanded(
          child: ListView(
            children: [
              for (final entry in _model.entries)
                ListTile(
                  leading: const Icon(Icons.attach_file),
                  title: Text(entry['filename'] as String),
                  subtitle: Text(
                    '# ${_model.channelName(entry['channel_id'] as String)} · ${entry['size_bytes']} bytes',
                  ),
                  onTap: () => _open(entry),
                ),
              if (_model.hasMore)
                TextButton(
                  onPressed: _model.loadMore,
                  child: const Text('Ver más archivos'),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
