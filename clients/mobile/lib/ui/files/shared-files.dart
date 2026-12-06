import 'package:flutter/material.dart';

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
  final _entries = <Map<String, dynamic>>[];
  String? _channel;
  String? _type;
  String? _next;
  DateTimeRange? _dates;
  String? _error;
  bool _loading = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  @override
  void didUpdateWidget(covariant SharedFilesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.groupId != widget.groupId) {
      _channel = null;
      _load(reset: true);
    }
  }

  Future<void> _load({required bool reset}) async {
    final request = ++_request;
    final groupId = widget.groupId;
    if (reset) {
      _entries.clear();
      _next = null;
    }
    setState(() {
      _loading = groupId != null;
      _error = null;
    });
    if (groupId == null) return;

    final dates = _dates;
    try {
      final page = await widget.api.shared(groupId, {
        if (_next != null) 'before': _next!,
        if (_channel != null) 'channel_id': _channel!,
        if (_type != null) 'media_type': _type!,
        if (dates != null) 'from': _day(dates.start),
        if (dates != null) 'to': _day(dates.end),
      });
      if (!mounted || request != _request) return;
      setState(() {
        _entries.addAll(page.items);
        _next = page.next;
      });
    } catch (_) {
      if (mounted && request == _request) {
        setState(() => _error = 'No se pudieron cargar los archivos.');
      }
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  static String _day(DateTime value) =>
      value.toIso8601String().split('T').first;

  Future<void> _selectDates() async {
    final selection = await showDateRangePicker(
      context: context,
      initialDateRange: _dates,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (mounted && selection != null) {
      _dates = selection;
      await _load(reset: true);
    }
  }

  Future<void> _open(Map<String, dynamic> entry) async {
    final filename = entry['filename'] as String;
    final fileId = entry['file_id'] as String;
    final channelId = entry['channel_id'] as String;
    final mediaType = entry['media_type'] as String;
    final image = mediaType.startsWith('image/')
        ? widget.api.download(fileId)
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
                  if (snapshot.hasError)
                    return const Text('Vista previa no disponible.');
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
                    channelName: _channelName(channelId),
                    aroundMessageId: entry['message_id'] as String,
                  ),
                ),
              );
            },
            child: const Text('Ir al mensaje'),
          ),
          TextButton(
            onPressed: () async {
              try {
                final file = await widget.api.download(fileId);
                if (mounted) await widget.api.save(file);
              } catch (_) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('No se pudo descargar el archivo.'),
                    ),
                  );
                }
              }
            },
            child: const Text('Descargar'),
          ),
        ],
      ),
    );
  }

  String _channelName(String id) =>
      widget.channels
          .where((channel) => channel['id'] == id)
          .map((channel) => channel['name'] as String)
          .firstOrNull ??
      'Canal';

  @override
  Widget build(BuildContext context) {
    if (widget.groupId == null) {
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
                value: _channel,
                onChanged: (value) {
                  _channel = value;
                  _load(reset: true);
                },
                items: [
                  const DropdownMenuItem(
                    value: null,
                    child: Text('Todos los canales'),
                  ),
                  for (final channel in widget.channels.where(
                    (channel) => channel['type'] == 'text',
                  ))
                    DropdownMenuItem(
                      value: channel['id'] as String,
                      child: Text('# ${channel['name']}'),
                    ),
                ],
              ),
              DropdownButton<String?>(
                value: _type,
                onChanged: (value) {
                  _type = value;
                  _load(reset: true);
                },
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
                  _dates == null ? 'Elegir fechas' : 'Cambiar fechas',
                ),
              ),
              if (_dates != null)
                TextButton(
                  onPressed: () {
                    _dates = null;
                    _load(reset: true);
                  },
                  child: const Text('Quitar fechas'),
                ),
            ],
          ),
        ),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null)
          TextButton(
            onPressed: () => _load(reset: _entries.isEmpty),
            child: Text('$_error Reintentar'),
          ),
        if (!_loading && _error == null && _entries.isEmpty && _next == null)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Text('No hay archivos compartidos.'),
          ),
        Expanded(
          child: ListView(
            children: [
              for (final entry in _entries)
                ListTile(
                  leading: const Icon(Icons.attach_file),
                  title: Text(entry['filename'] as String),
                  subtitle: Text(
                    '# ${_channelName(entry['channel_id'] as String)} · ${entry['size_bytes']} bytes',
                  ),
                  onTap: () => _open(entry),
                ),
              if (_next != null && !_loading)
                TextButton(
                  onPressed: () => _load(reset: false),
                  child: const Text('Ver más archivos'),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
