import '../../data/core/userChannelRepository.dart';
import '../../data/reports/reportsRepository.dart';
import '../../ViewModels/shell/mainMenuViewModel.dart';
import '../../data/groups/groupRepository.dart';

import 'package:flutter/material.dart';
import 'package:mobile/ui/files/shared-files.dart';
import 'package:mobile/ui/groups/create-group.dart';
import 'package:mobile/ui/groups/join-group.dart';
import 'package:mobile/ui/projects/projects.dart';
import 'package:mobile/ui/reports/reports.dart';
import 'package:mobile/ui/theme/app-theme-extension.dart';

import '../../data/files/channel_files_api.dart';
import '../text/text-channel.dart';
import '../voice/voice-channel.dart';
import '../../data/voice/voiceRepository.dart';

class MainShellScreen extends StatefulWidget {
  const MainShellScreen({super.key, this.events, required this.reports, this.files, this.repository, this.voice});

  final ReportsRepository reports;
  final VoiceRepository? voice;
  final ChannelFilesApi? files;
  final Stream<UserChannelEvent>? events;
  final GroupRepository? repository;

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> {
  int _currentIndex = 0;
  late final MainMenuViewModel model;
  List<Widget> get _views => [
    Builder(
      builder: (context) => Center(
        child: Text(
          'Selecciona un canal para empezar',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 15,
          ),
        ),
      ),
    ),
    if (widget.files case final files?)
      SharedFilesScreen(
        api: files,
        groupId: model.groupId,
        channels: model.channels,
      )
    else
      const Center(child: Text('Selecciona un grupo para ver sus archivos.')),
    if (_currentIndex == 2 &&
        model.groupId != null &&
        widget.repository != null)
      ProjectsAndTasksScreen(
        events: widget.events,
        key: ValueKey(model.groupId),
        repository: widget.repository!,
        groupId: model.groupId!,
      )
    else
      const Center(child: Text('Selecciona un grupo para ver sus proyectos.')),
    if (model.canViewReports)
      ReportsScreen(
        key: ValueKey(model.groupId),
        groupId: model.groupId!,
        checkAccess: model.refreshReportAccess,
        repository: widget.reports,
      )
    else
      Center(
        child: Text(
          model.groupId == null
              ? 'Selecciona un grupo para ver sus reportes.'
              : 'Solo los administradores pueden consultar los reportes del grupo.',
        ),
      ),
  ];

  @override
  void initState() {
    super.initState();
    model = MainMenuViewModel(widget.repository, events: widget.events)..addListener(_refresh);
    _loadGroups();
  }

  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _loadGroups({String? preferredId}) async {
    await model.load(preferredId: preferredId);
    _showChannelError();
  }

  Future<void> _selectGroup(String? id) async {
    await model.select(id);
    if (model.groupId == id) _showChannelError();
  }

  void _showChannelError() {
    if (mounted && model.channelError != null)
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(model.channelError!)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final appColors = theme.extension<AppThemeColors>()!;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: appColors.divider),
        ),
        iconTheme: IconThemeData(color: colorScheme.onSurface),
        actions: [
          IconButton(
            tooltip: 'Notificaciones',
            icon: Icon(
              Icons.notifications_none,
              size: 26,
              color: colorScheme.onSurface,
            ),
            onPressed: () => Navigator.pushNamed(context, '/notifications'),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 16.0, left: 8.0),
            child: Semantics(
              button: true,
              label: 'Mi perfil',
              child: GestureDetector(
                onTap: () => Navigator.pushNamed(context, '/profile'),
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: colorScheme.primary, width: 1.5),
                    color: appColors.selectedItem,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '?',
                    style: TextStyle(
                      color: colorScheme.primary,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      drawer: _buildDrawer(colorScheme, appColors),
      body: IndexedStack(index: _currentIndex, children: _views),
    );
  }

  Widget _buildDrawer(ColorScheme colorScheme, AppThemeColors appColors) {
    return Drawer(
      backgroundColor: appColors.sidePanel,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 16, 20),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Selecciona un grupo',
                    style: TextStyle(
                      color: colorScheme.onSurface,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Configuración del grupo',
                    onPressed: model.groupId == null || model.busy
                        ? null
                        : () async {
                            final selected = model.groupId;
                            await Navigator.pushNamed(
                              context,
                              '/group-settings',
                              arguments: selected,
                            );
                            if (mounted)
                              await _loadGroups(preferredId: selected);
                          },
                    style: IconButton.styleFrom(
                      side: BorderSide(color: colorScheme.outline),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                      padding: const EdgeInsets.all(6),
                      minimumSize: const Size(32, 32),
                    ),
                    icon: Icon(
                      Icons.settings_outlined,
                      color: colorScheme.onSurface,
                      size: 20,
                    ),
                  ),
                ],
              ),
            ),
            Divider(color: appColors.divider, height: 1),
            if (model.busy)
              const LinearProgressIndicator()
            else if ((model.error != null))
              TextButton(
                onPressed: _loadGroups,
                child: const Text('Reintentar carga de grupos'),
              )
            else if (model.groups.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: DropdownButton<String>(
                  value: model.groupId,
                  isExpanded: true,
                  onChanged: _selectGroup,
                  items: model.groups
                      .map(
                        (group) => DropdownMenuItem(
                          value: group['id'] as String,
                          child: Text(
                            group['name'] as String,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            if (!model.busy &&
                model.error == null &&
                model.groups.isEmpty &&
                widget.files != null)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text('Todavía no tienes grupos.'),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 16),
                children: [
                  _buildSectionHeader('CANALES DE TEXTO', colorScheme),
                  for (final channel in model.channels.where(
                    (channel) => channel['type'] == 'text',
                  ))
                    ListTile(
                      dense: true,
                      title: Text('# ${channel['name']}'),
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => TextChannelView(
                              api: widget.files!,
                              channelId: channel['id'] as String,
                              channelName: channel['name'] as String,
                              channelDescription:
                                  channel['description'] as String? ?? '',
                            ),
                          ),
                        );
                      },
                    ),
                  const SizedBox(height: 32),
                  _buildSectionHeader('CANALES DE VOZ', colorScheme),
                  for (final channel in model.channels.where(
                    (c) => c['type'] == 'voice',
                  ))
                    ListTile(
                      leading: const Icon(Icons.volume_up_outlined),
                      title: Text(channel['name'] as String),
                      onTap: widget.voice == null
                          ? null
                          : () {
                              Navigator.pop(context);
                              Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => VoiceChannelView(
                                    repository: widget.voice!,
                                    channelId: channel['id'] as String,
                                    channelName: channel['name'] as String,
                                  ),
                                ),
                              );
                            },
                    ),
                  const SizedBox(height: 48),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 8,
                    ),
                    child: Text(
                      'GRUPO',
                      style: TextStyle(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  _buildSidebarItem(
                    'Archivos compartidos',
                    1,
                    Icons.folder_outlined,
                    colorScheme,
                    appColors,
                  ),
                  _buildSidebarItem(
                    'Proyectos y tareas',
                    2,
                    Icons.checklist_outlined,
                    colorScheme,
                    appColors,
                  ),
                  if (model.canViewReports)
                    _buildSidebarItem(
                      'Reportes',
                      3,
                      Icons.bar_chart_outlined,
                      colorScheme,
                      appColors,
                    ),
                ],
              ),
            ),
            Divider(color: appColors.divider, height: 1),
            Padding(
              padding: const EdgeInsets.all(20.0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colorScheme.surface,
                    border: Border.all(color: colorScheme.outline, width: 1.5),
                  ),
                  child: IconButton(
                    tooltip: 'Crear o unirse a un grupo',
                    icon: Icon(Icons.add, color: colorScheme.primary, size: 22),
                    onPressed: () {
                      _showGroupOptionsModal(context, colorScheme, appColors);
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showGroupOptionsModal(
    BuildContext context,
    ColorScheme colorScheme,
    AppThemeColors appColors,
  ) {
    showModalBottomSheet(
      context: context,
      backgroundColor: colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: appColors.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: appColors.selectedItem,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.group_add_outlined,
                    color: colorScheme.primary,
                  ),
                ),
                title: Text(
                  'Crear grupo',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
                subtitle: Text(
                  'Inicia una nueva comunidad',
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
                onTap: widget.repository == null || model.busy
                    ? null
                    : () async {
                        Navigator.pop(sheetContext);
                        final group = await showDialog<Map<String, dynamic>>(
                          context: context,
                          barrierDismissible: false,
                          builder: (_) =>
                              CreateGroupDialog(repository: widget.repository!),
                        );
                        if (!mounted || group == null) return;
                        await _loadGroups(preferredId: group['id'] as String);
                      },
              ),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: appColors.highlight,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.login_outlined,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                title: Text(
                  'Unirse a un grupo',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
                subtitle: Text(
                  'Ingresa con un código de invitación',
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
                onTap: widget.repository == null || model.busy
                    ? null
                    : () async {
                        Navigator.pop(sheetContext);
                        final id = await showDialog<String>(
                          context: context,
                          barrierDismissible: false,
                          builder: (_) =>
                              JoinGroupDialog(repository: widget.repository!),
                        );
                        if (mounted && id != null)
                          await _loadGroups(preferredId: id);
                      },
              ),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSectionHeader(String title, ColorScheme colorScheme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontSize: 12,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.5,
            ),
          ),
          Icon(Icons.add, color: colorScheme.onSurfaceVariant, size: 16),
        ],
      ),
    );
  }

  Widget _buildSidebarItem(
    String title,
    int index,
    IconData icon,
    ColorScheme colorScheme,
    AppThemeColors appColors,
  ) {
    final isSelected = _currentIndex == index;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        hoverColor: appColors.highlight,
        highlightColor: appColors.highlight,
        onTap: () {
          setState(() => _currentIndex = index);
          Navigator.pop(context);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? appColors.selectedItem : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              // Barra lateral indicadora del elemento activo (accesibilidad WCAG 2.2)
              Container(
                width: 4,
                height: 20,
                decoration: BoxDecoration(
                  color: isSelected ? colorScheme.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 10),
              Icon(
                icon,
                size: 18,
                color: isSelected
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: isSelected
                        ? colorScheme.onSurface
                        : colorScheme.onSurfaceVariant,
                    fontSize: 14,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
