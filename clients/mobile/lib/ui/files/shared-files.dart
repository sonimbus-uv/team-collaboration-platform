import '../../utilities/app_errors.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../ViewModels/files/sharedFilesViewModel.dart';
import '../../data/files/channel_files_api.dart';
import '../../data/groups/groupRepository.dart';
import '../shell/workspace_widgets.dart';
import '../groups/channel_details.dart';
import '../text/text-channel.dart';
import '../theme/app-theme-extension.dart';

class SharedFilesScreen extends StatefulWidget {
  const SharedFilesScreen({
    super.key,
    required this.api,
    required this.groupId,
    required this.channels,
    this.groupName,
    this.canShare = true,
    this.loadAvatars,
    this.channelEditor,
  });

  final ChannelFilesApi api;
  final String? groupId;
  final List<Map<String, dynamic>> channels;
  final String? groupName;
  final bool canShare;
  final GroupAvatarLoader? loadAvatars;
  final SaveChannelDetails? Function(String channelId)? channelEditor;

  @override
  State<SharedFilesScreen> createState() => _SharedFilesScreenState();
}

class _SharedFilesScreenState extends State<SharedFilesScreen> {
  final TextEditingController _searchController = TextEditingController();
  late SharedFilesViewModel _model;
  bool _filtersVisible = false;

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
      _searchController.clear();
      _bind();
    } else if (oldWidget.groupId != widget.groupId ||
        oldWidget.channels != widget.channels) {
      _model.updateContext(groupId: widget.groupId, channels: widget.channels);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _model.dispose();
    super.dispose();
  }

  Future<void> _applySearch() => _model.setSearchQuery(_searchController.text);

  Future<void> _clearAllFilters() {
    _searchController.clear();
    return _model.clearFilters();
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

  static String _formatRange(DateTimeRange range) {
    String shortDate(DateTime value) {
      final day = value.day.toString().padLeft(2, '0');
      final month = value.month.toString().padLeft(2, '0');
      return '$day/$month/${value.year}';
    }

    return '${shortDate(range.start)} - ${shortDate(range.end)}';
  }

  static IconData _iconForType(String mediaType) {
    if (mediaType.startsWith('image/')) return Icons.image_outlined;
    return switch (mediaType) {
      'application/pdf' => Icons.picture_as_pdf_outlined,
      'text/csv' ||
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' ||
      'application/vnd.oasis.opendocument.spreadsheet' =>
        Icons.table_chart_outlined,
      'application/vnd.openxmlformats-officedocument.presentationml.presentation' ||
      'application/vnd.oasis.opendocument.presentation' =>
        Icons.slideshow_outlined,
      'application/zip' => Icons.folder_zip_outlined,
      _ => Icons.description_outlined,
    };
  }

  Future<void> _open(Map<String, dynamic> entry) async {
    final filename = entry['filename'] as String;
    final fileId = entry['file_id'] as String;
    final channelId = entry['channel_id'] as String;
    final mediaType = entry['media_type'] as String;
    final sizeBytes = entry['size_bytes'] as int;
    final sharedAt = SharedFilesViewModel.formatSharedAt(
      entry['shared_at'] as String?,
    );
    final authorName = (entry['author_name'] as String?)?.trim();
    final displayAuthor = authorName != null && authorName.isNotEmpty
        ? authorName
        : 'Usuario';
    final channelName = _model.channelName(channelId);
    final typeLabel = SharedFilesViewModel.shortTypeLabel(mediaType);
    final sizeLabel = SharedFilesViewModel.formatFileSize(sizeBytes);
    final imageFuture = mediaType.startsWith('image/')
        ? _model.fetchPreview(fileId)
        : null;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final colorScheme = theme.colorScheme;
        final appColors =
            theme.extension<AppThemeColors>() ?? AppThemeColors.light;

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: ListenableBuilder(
              listenable: _model,
              builder: (context, _) {
                final downloading = _model.isDownloading(fileId);

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Vista previa',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Cerrar vista previa',
                          icon: Icon(
                            Icons.close,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          onPressed: () => Navigator.pop(sheetContext),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Container(
                      height: 200,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: appColors.highlight,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: appColors.divider),
                      ),
                      alignment: Alignment.center,
                      child: imageFuture != null
                          ? FutureBuilder<SelectedFile>(
                              future: imageFuture,
                              builder: (context, snapshot) {
                                if (snapshot.hasData) {
                                  return ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.memory(
                                      snapshot.data!.bytes,
                                      height: 176,
                                      fit: BoxFit.contain,
                                      cacheWidth: 720,
                                      errorBuilder: (_, failure, stack) {
                                        AppErrors.record(
                                          'files.image',
                                          failure,
                                          stack ?? StackTrace.empty,
                                        );
                                        return const Text(
                                          'La imagen no se puede mostrar.',
                                        );
                                      },
                                    ),
                                  );
                                }
                                if (snapshot.hasError) {
                                  final error = snapshot.error;
                                  final message = error is FilesFailure
                                      ? error.message
                                      : 'Vista previa no disponible.';
                                  return Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.broken_image_outlined,
                                        size: 40,
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        message,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  );
                                }
                                return Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const CircularProgressIndicator(),
                                    const SizedBox(height: 12),
                                    Text(
                                      'Cargando vista previa…',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                );
                              },
                            )
                          : Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  _iconForType(mediaType),
                                  size: 56,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: appColors.selectedItem,
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Text(
                                    typeLabel,
                                    style: TextStyle(
                                      color: colorScheme.primary,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      filename,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Compartido por $displayAuthor en # $channelName',
                      style: TextStyle(
                        fontSize: 14,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      sharedAt.isEmpty
                          ? '$typeLabel · $sizeLabel'
                          : '$typeLabel · $sizeLabel · $sharedAt',
                      style: TextStyle(
                        fontSize: 13,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton.icon(
                      onPressed: downloading
                          ? null
                          : () async {
                              final result = await _model.downloadFile(fileId);
                              if (!mounted) return;
                              if (result.removedFromList &&
                                  sheetContext.mounted) {
                                Navigator.pop(sheetContext);
                              }
                              if (result.errorMessage case final message?) {
                                ScaffoldMessenger.of(this.context).showSnackBar(
                                  SnackBar(content: Text(message)),
                                );
                              } else if (result.savedFilename
                                  case final name?) {
                                ScaffoldMessenger.of(this.context).showSnackBar(
                                  SnackBar(
                                    content: Text('Archivo guardado: $name'),
                                  ),
                                );
                              }
                            },
                      icon: downloading
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: colorScheme.onPrimary,
                              ),
                            )
                          : const Icon(Icons.download_outlined),
                      label: Text(
                        downloading ? 'Descargando…' : 'Descargar',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colorScheme.primary,
                        foregroundColor: colorScheme.onPrimary,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(sheetContext);
                        Navigator.push(
                          this.context,
                          MaterialPageRoute<void>(
                            builder: (_) => TextChannelView(
                              api: widget.api,
                              channelId: channelId,
                              channelName: channelName,
                              channelDescription:
                                  widget.channels
                                          .where(
                                            (channel) =>
                                                channel['id'] == channelId,
                                          )
                                          .firstOrNull?['description']
                                      as String? ??
                                  '',
                              saveDetails: widget.channelEditor?.call(
                                channelId,
                              ),
                              aroundMessageId: entry['message_id'] as String,
                              loadAvatars: widget.loadAvatars,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.chat_bubble_outline),
                      label: const Text('Ir al mensaje'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colorScheme.onSurface,
                        side: BorderSide(color: colorScheme.outline),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildFiltersSection(
    ColorScheme colorScheme,
    AppThemeColors appColors,
  ) {
    final textChannels = _model.textChannels.toList();
    final selectedChannel =
        textChannels.any((channel) => channel['id'] == _model.channelId)
        ? _model.channelId
        : null;
    final showClearFilters =
        _model.hasActiveFilters || _searchController.text.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(16),
      color: appColors.highlight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  cursorColor: colorScheme.primary,
                  style: TextStyle(color: colorScheme.onSurface, fontSize: 14),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _applySearch(),
                  decoration: InputDecoration(
                    labelText: 'Buscar por nombre',
                    hintText: 'Nombre del archivo',
                    prefixIcon: Icon(
                      Icons.search,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    suffixIcon: _searchController.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Limpiar búsqueda',
                            onPressed: () {
                              _searchController.clear();
                              unawaited(_model.setSearchQuery(''));
                            },
                            icon: const Icon(Icons.close, size: 18),
                          ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    filled: true,
                    fillColor: colorScheme.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: colorScheme.outlineVariant),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: colorScheme.outlineVariant),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: _model.loading ? null : _applySearch,
                style: ElevatedButton.styleFrom(
                  backgroundColor: colorScheme.primary,
                  foregroundColor: colorScheme.onPrimary,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: const Text(
                  'Buscar',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildFilterDropdown(
                  label: 'Tipo',
                  value: _model.mediaType,
                  onChanged: _model.selectMediaType,
                  colorScheme: colorScheme,
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        'Todos los tipos',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    for (final option in SharedFilesViewModel.supportedTypes)
                      DropdownMenuItem<String?>(
                        value: option.mediaType,
                        child: Text(
                          option.label,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildFilterDropdown(
                  label: 'Canal',
                  value: selectedChannel,
                  onChanged: _model.selectChannel,
                  colorScheme: colorScheme,
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        'Todos los canales',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    for (final channel in textChannels)
                      DropdownMenuItem<String?>(
                        value: channel['id'] as String,
                        child: Text(
                          '# ${channel['name']}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                button: true,
                label: _model.dates == null
                    ? 'Filtrar por rango de fechas'
                    : 'Cambiar rango de fechas: ${_formatRange(_model.dates!)}',
                child: OutlinedButton.icon(
                  onPressed: _selectDates,
                  icon: const Icon(Icons.calendar_today_outlined, size: 16),
                  label: Text(
                    _model.dates == null
                        ? 'Cualquier fecha'
                        : _formatRange(_model.dates!),
                  ),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: colorScheme.surface,
                    foregroundColor: colorScheme.onSurface,
                    side: BorderSide(color: colorScheme.outlineVariant),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
              if (_model.dates != null)
                TextButton(
                  onPressed: _model.clearDates,
                  child: const Text('Quitar fechas'),
                ),
              if (showClearFilters)
                TextButton.icon(
                  onPressed: _clearAllFilters,
                  icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                  label: const Text('Limpiar filtros'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFilterDropdown({
    required String label,
    required String? value,
    required ValueChanged<String?> onChanged,
    required ColorScheme colorScheme,
    required List<DropdownMenuItem<String?>> items,
  }) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        filled: true,
        fillColor: colorScheme.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String?>(
          value: value,
          isExpanded: true,
          isDense: true,
          dropdownColor: colorScheme.surface,
          style: TextStyle(color: colorScheme.onSurface, fontSize: 14),
          onChanged: onChanged,
          items: items,
        ),
      ),
    );
  }

  Future<void> _addFile() async {
    final groupId = widget.groupId;
    final channels = _model.textChannels.toList();
    if (channels.isEmpty) return;
    final channel = channels.length == 1
        ? channels.single
        : await showDialog<Map<String, dynamic>>(
            context: context,
            builder: (dialog) => SimpleDialog(
              title: const Text('¿En qué canal quieres compartirlo?'),
              children: [
                for (final channel in channels)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(dialog, channel),
                    child: Text('# ${channel['name']}'),
                  ),
              ],
            ),
          );
    if (!mounted || channel == null || groupId != widget.groupId) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => TextChannelView(
          api: widget.api,
          channelId: channel['id'] as String,
          channelName: channel['name'] as String,
          channelDescription: channel['description'] as String? ?? '',
          saveDetails: widget.channelEditor?.call(channel['id'] as String),
          pickAttachmentOnOpen: true,
          loadAvatars: widget.loadAvatars,
        ),
      ),
    );
    if (mounted && groupId == widget.groupId) await _model.load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final palette = theme.extension<AppThemeColors>() ?? AppThemeColors.light;

    if (_model.groupId == null) {
      return const Center(
        child: Text('Selecciona un grupo para ver sus archivos.'),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _model.load(reset: true),
      child: ListView(
        padding: const EdgeInsets.all(16),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          WorkspaceHeading(
            group: widget.groupName,
            title: 'Archivos compartidos',
            description: 'Abre los documentos disponibles en este grupo.',
          ),
          const SizedBox(height: 16),
          WorkspacePanel(
            title: 'Documentos',
            action: IconButton(
              tooltip: _filtersVisible ? 'Ocultar filtros' : 'Filtrar archivos',
              isSelected: _filtersVisible || _model.hasActiveFilters,
              onPressed: () =>
                  setState(() => _filtersVisible = !_filtersVisible),
              icon: const Icon(Icons.filter_list),
            ),
            children: [
              if (_filtersVisible) _buildFiltersSection(colors, palette),
              if (_model.loading) const LinearProgressIndicator(),
              if (_model.error case final error?) ...[
                Text(error, style: TextStyle(color: colors.error)),
                TextButton(
                  onPressed: _model.retry,
                  child: const Text('Reintentar'),
                ),
              ],
              if (_model.isEmptyState)
                Text(
                  _model.hasActiveFilters
                      ? 'No hay archivos con los filtros seleccionados.'
                      : 'Todavía no se han compartido archivos.',
                ),
              for (final entry in _model.entries) _fileRow(entry),
              if (_model.hasMore)
                TextButton(
                  onPressed: _model.loading ? null : _model.loadMore,
                  child: const Text('Ver más archivos'),
                ),
              if (widget.canShare &&
                  !kIsWeb &&
                  defaultTargetPlatform == TargetPlatform.android &&
                  _model.textChannels.isNotEmpty)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: OutlinedButton.icon(
                      onPressed: _addFile,
                      icon: const Icon(Icons.add),
                      label: const Text('Añadir archivo'),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _fileRow(Map<String, dynamic> entry) {
    final fileId = entry['file_id'] as String;
    final mediaType = entry['media_type'] as String;
    final channel = _model.channelName(entry['channel_id'] as String);
    final size = SharedFilesViewModel.formatFileSize(
      entry['size_bytes'] as int,
    );
    return WorkspaceRow(
      icon: _iconForType(mediaType),
      title: entry['filename'] as String,
      subtitle: '# $channel · $size',
      trailing: _model.isDownloading(fileId)
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : null,
      onTap: () => _open(entry),
    );
  }
}
