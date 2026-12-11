import '../../utilities/app_errors.dart';

import 'package:flutter/material.dart';

import '../../ViewModels/groups/channelsViewModel.dart';
import '../../ViewModels/shell/mainMenuViewModel.dart';
import '../../data/auth/authRepository.dart';
import '../../data/core/userChannelRepository.dart';
import '../../data/files/channel_files_api.dart';
import '../../data/groups/groupRepository.dart';
import '../../data/reports/reportsRepository.dart';
import '../../data/voice/voiceRepository.dart';
import '../files/shared-files.dart';
import '../groups/channels-panel.dart';
import '../groups/channel_details.dart';
import '../groups/create-group.dart';
import '../groups/group-settings.dart';
import '../groups/invitation-panel.dart';
import '../groups/join-group.dart';
import '../profile/profile.dart';
import '../projects/projects.dart';
import '../reports/reports.dart';
import '../text/text-channel.dart';
import '../theme/app-theme-extension.dart';
import '../voice/voice-channel.dart';
import 'workspace_widgets.dart';
import 'welcome.dart';

class MainShellScreen extends StatefulWidget {
  const MainShellScreen({
    super.key,
    required this.auth,
    required this.reports,
    this.events,
    this.files,
    this.repository,
    this.voice,
  });

  final AuthRepository auth;
  final ReportsRepository reports;
  final VoiceRepository? voice;
  final ChannelFilesApi? files;
  final Stream<UserChannelEvent>? events;
  final GroupRepository? repository;

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> {
  int _current = 0;
  bool _openingChannelEditor = false;
  bool _openingInvitation = false;
  bool _enteringGroup = false;
  final _visited = {0};
  late final MainMenuViewModel _model;

  String? get _groupName =>
      _model.groups
              .where((group) => group['id'] == _model.groupId)
              .firstOrNull?['name']
          as String?;

  @override
  void initState() {
    super.initState();
    _model = MainMenuViewModel(widget.repository, events: widget.events)
      ..load();
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  void _switchTab(int index) {
    if (_current == index) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _current = index;
      _visited.add(index);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _model,
    builder: (context, _) {
      if (_model.groupId == null && widget.repository != null) {
        return WelcomeScreen(
          auth: widget.auth,
          loading: _model.busy,
          error: _model.error,
          onCreate: () => _enterGroup(create: true),
          onJoin: () => _enterGroup(create: false),
          onRetry: _model.load,
        );
      }
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final palette = theme.extension<AppThemeColors>()!;
      return Scaffold(
        appBar: AppBar(
          backgroundColor: colors.surface,
          surfaceTintColor: Colors.transparent,
          toolbarHeight: 62,
          titleSpacing: 16,
          title: Semantics(
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: _showGroups,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const WorkspaceIcon(Icons.monitor_heart_outlined),
                  const SizedBox(width: 9),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Sonimbus', style: theme.textTheme.labelMedium),
                        Text(
                          _groupName ?? 'Mis grupos',
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.keyboard_arrow_down, size: 18),
                ],
              ),
            ),
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Divider(height: 1, color: palette.divider),
          ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: IndexedStack(
              index: _current,
              sizing: StackFit.expand,
              children: [
                for (var tab = 0; tab < 5; tab++)
                  TickerMode(
                    enabled: _current == tab,
                    child: _visited.contains(tab)
                        ? _buildTab(tab)
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: palette.divider)),
          ),
          child: NavigationBar(
            backgroundColor: colors.surface,
            surfaceTintColor: Colors.transparent,
            indicatorColor: palette.selectedItem,
            height: 64,
            selectedIndex: _current,
            onDestinationSelected: _switchTab,
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                label: 'Inicio',
              ),
              NavigationDestination(icon: Icon(Icons.tag), label: 'Canales'),
              NavigationDestination(
                icon: Icon(Icons.folder_outlined),
                label: 'Archivos',
              ),
              NavigationDestination(
                icon: Icon(Icons.folder_open_outlined),
                label: 'Proyectos',
              ),
              NavigationDestination(
                icon: Icon(Icons.person_outline),
                label: 'Perfil',
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _buildTab(int tab) {
    if (tab == 4) {
      return ProfileScreen(repository: widget.auth, embedded: true);
    }
    final groupId = _model.groupId;
    if (groupId == null) {
      final message =
          _model.error ?? 'Crea un grupo o únete con un código de invitación.';
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _model.busy
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(message, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _model.error != null
                          ? _model.load
                          : _showGroups,
                      child: Text(
                        _model.error != null ? 'Reintentar' : 'Ver grupos',
                      ),
                    ),
                  ],
                ),
        ),
      );
    }
    return switch (tab) {
      0 || 1 => _channelPage(home: tab == 0),
      2 =>
        widget.files == null
            ? const Center(child: Text('Archivos no disponibles.'))
            : SharedFilesScreen(
                key: ValueKey(groupId),
                api: widget.files!,
                groupId: groupId,
                groupName: _groupName,
                loadAvatars: _avatarLoader(groupId),
                channelEditor: (id) => _channelEditor(groupId, id, 'text'),
                canShare: !_model.groups.any(
                  (group) =>
                      group['id'] == groupId && group['archived_at'] != null,
                ),
                channels: _model.channels,
              ),
      3 =>
        widget.repository == null
            ? const Center(child: Text('Proyectos no disponibles.'))
            : ProjectsAndTasksScreen(
                key: ValueKey(groupId),
                repository: widget.repository!,
                events: widget.events,
                groupId: groupId,
                tabActive: _current == tab,
              ),
      _ => const SizedBox.shrink(),
    };
  }

  Future<void> _enterGroup({required bool create}) async {
    final repository = widget.repository;
    if (repository == null || _enteringGroup || _model.busy) return;
    _enteringGroup = true;
    try {
      final String? id;
      if (create) {
        final group = await showDialog<Map<String, dynamic>>(
          context: context,
          barrierDismissible: false,
          builder: (_) => CreateGroupDialog(repository: repository),
        );
        id = group?['id'] as String?;
      } else {
        id = await showDialog<String>(
          context: context,
          barrierDismissible: false,
          builder: (_) => JoinGroupDialog(repository: repository),
        );
      }
      if (mounted && id != null) {
        await _model.load(preferredId: id);
        if (mounted && _model.groupId == id) _switchTab(0);
      }
    } finally {
      _enteringGroup = false;
    }
  }

  Widget _channelPage({required bool home}) {
    final groupId = _model.groupId;
    final repository = widget.repository;
    return ListView(
      key: PageStorageKey((home, groupId)),
      padding: const EdgeInsets.all(16),
      children: [
        if (!home) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: WorkspaceHeading(
                  group: _groupName,
                  title: 'Canales',
                  description: 'Elige cómo conversar con el grupo.',
                ),
              ),
              if (_model.canInvite)
                IconButton(
                  tooltip: 'Invitar al grupo',
                  onPressed: _openingInvitation ? null : _inviteToGroup,
                  icon: const Icon(Icons.person_add_alt_outlined),
                ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        if (_model.loadingChannels)
          const LinearProgressIndicator()
        else if (_model.channelError != null)
          WorkspacePanel(
            children: [
              Text(_model.channelError!),
              TextButton(
                onPressed: () => _model.select(_model.groupId),
                child: const Text('Reintentar'),
              ),
            ],
          )
        else ...[
          _channelPanel('Canales de texto', 'text'),
          const SizedBox(height: 10),
          _channelPanel('Canales de voz', 'voice'),
        ],
        if (home && repository != null && groupId != null) ...[
          const SizedBox(height: 10),
          WorkspacePanel(
            children: [
              WorkspaceRow(
                icon: Icons.folder_open_outlined,
                title: 'Proyectos',
                onTap: () => _switchTab(3),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _channelPanel(String title, String type) {
    final channels = _model.channels.where(
      (channel) => channel['type'] == type,
    );
    return WorkspacePanel(
      title: title,
      action: !_model.canManageChannels
          ? null
          : IconButton(
              tooltip: type == 'text'
                  ? 'Crear canal de texto'
                  : 'Crear canal de voz',
              onPressed: _openingChannelEditor
                  ? null
                  : () => _createChannel(type),
              icon: const Icon(Icons.add),
            ),
      children: [
        if (channels.isEmpty)
          Text(
            type == 'text'
                ? 'Todavía no hay canales de texto.'
                : 'Todavía no hay canales de voz.',
          ),
        for (final channel in channels)
          _channelRow(channel, () => _openChannel(channel)),
      ],
    );
  }

  bool _canOpen(Map<String, dynamic> channel) =>
      channel['type'] == 'text' ? widget.files != null : widget.voice != null;

  Widget _channelRow(Map<String, dynamic> channel, VoidCallback onTap) {
    final text = channel['type'] == 'text';
    final description = channel['description'] as String?;
    final row = WorkspaceRow(
      icon: text ? Icons.tag : Icons.volume_up_outlined,
      title: text ? '# ${channel['name']}' : channel['name'] as String,
      subtitle: description?.isNotEmpty == true
          ? description
          : (text ? null : 'Canal de voz'),
      onTap: _canOpen(channel) ? onTap : null,
      showChevron: _canOpen(channel),
    );
    return _model.canManageChannels
        ? SwipeChannelActions(
            key: ValueKey(channel['id']),
            onDelete: () => _deleteChannel(channel),
            child: row,
          )
        : row;
  }

  Future<void> _deleteChannel(Map<String, dynamic> channel) async {
    final groupId = _model.groupId;
    final repository = widget.repository;
    if (groupId == null || repository == null || !_model.canManageChannels)
      return;
    final name = channel['name'];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) {
        final colors = Theme.of(dialog).colorScheme;
        return AlertDialog(
          title: const Text('¿Eliminar este canal?'),
          content: Text(
            channel['type'] == 'text'
                ? '«$name» dejará de estar disponible para el grupo. Se perderá el acceso al historial de mensajes y a sus archivos adjuntos desde el canal.'
                : '«$name» dejará de estar disponible para el grupo y se cerrará el acceso a la sala de voz.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
              ),
              child: const Text('Eliminar'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted || groupId != _model.groupId) return;
    final editor = ChannelsViewModel(repository, groupId);
    try {
      final deleted =
          await editor.load() && await editor.delete(channel['id'] as String);
      if (!mounted || groupId != _model.groupId) return;
      if (deleted) {
        await _model.select(groupId);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(editor.error ?? 'No se pudo eliminar el canal.'),
          ),
        );
      }
    } finally {
      editor.dispose();
    }
  }

  void _openChannel(Map<String, dynamic> channel) {
    if (!_canOpen(channel)) return;
    final id = channel['id'] as String;
    final name = channel['name'] as String;
    final groupId = _model.groupId;
    final loadAvatars = _avatarLoader(groupId);
    final description = channel['description'] as String? ?? '';
    final save = groupId == null
        ? null
        : _channelEditor(groupId, id, channel['type'] as String);
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => channel['type'] == 'text'
            ? TextChannelView(
                api: widget.files!,
                channelId: id,
                channelName: name,
                channelDescription: description,
                saveDetails: save,
                loadAvatars: loadAvatars,
              )
            : VoiceChannelView(
                repository: widget.voice!,
                channelId: id,
                channelName: name,
                channelDescription: description,
                saveDetails: save,
                loadAvatars: loadAvatars,
              ),
      ),
    );
  }

  SaveChannelDetails? _channelEditor(String groupId, String id, String type) {
    final repository = widget.repository;
    if (repository == null ||
        groupId != _model.groupId ||
        !_model.canManageChannels)
      return null;
    return (name, description) async {
      final editor = ChannelsViewModel(repository, groupId);
      try {
        if (!await editor.load() ||
            !await editor.save(
              id: id,
              name: name,
              description: description,
              type: type,
            )) {
          return editor.error ?? 'No se pudo actualizar el canal.';
        }
        if (mounted && groupId == _model.groupId) await _model.select(groupId);
        return null;
      } finally {
        editor.dispose();
      }
    };
  }

  GroupAvatarLoader? _avatarLoader(String? id) {
    final repository = widget.repository;
    if (id == null || repository == null) return null;
    return () async {
      try {
        return await repository.memberAvatars(id);
      } catch (failure, stack) {
        AppErrors.record('groups.avatars', failure, stack);
        return const {};
      }
    };
  }

  Future<void> _inviteToGroup() async {
    final id = _model.groupId;
    final repository = widget.repository;
    if (id == null || repository == null || _openingInvitation) return;
    setState(() => _openingInvitation = true);
    try {
      final allowed = await _model.checkInvitationAccess(id);
      if (!mounted || id != _model.groupId) return;
      if (!allowed) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _model.error ?? 'Tu rol no tiene permiso para invitar.',
            ),
          ),
        );
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (_) => InviteCodeDialog(repository: repository, groupId: id),
      );
    } finally {
      if (mounted) setState(() => _openingInvitation = false);
    }
  }

  Future<void> _createChannel(String type) async {
    final groupId = _model.groupId;
    final repository = widget.repository;
    if (groupId == null || repository == null || _openingChannelEditor) return;
    setState(() => _openingChannelEditor = true);
    final editor = ChannelsViewModel(repository, groupId);
    try {
      final loaded = await editor.load();
      if (!mounted || _model.groupId != groupId) return;
      if (!loaded || !editor.canManage) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              editor.error ?? 'No puedes crear canales en este grupo.',
            ),
          ),
        );
        return;
      }
      final saved = await showChannelEditor(
        context,
        model: editor,
        initialType: type,
      );
      if (mounted && saved == true && _model.groupId == groupId) {
        await _model.select(groupId);
      }
    } finally {
      editor.dispose();
      if (mounted) setState(() => _openingChannelEditor = false);
    }
  }

  Future<void> _showGroups() async {
    final choice = await showModalBottomSheet<({String action, String? id})>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheet).height * .72,
        ),
        child: SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            children: [
              Text('Mis grupos', style: Theme.of(sheet).textTheme.titleLarge),
              for (final group in _model.groups)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const WorkspaceIcon(Icons.groups_outlined),
                  title: Text(group['name'] as String),
                  selected: group['id'] == _model.groupId,
                  trailing: group['id'] == _model.groupId
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.pop(sheet, (
                    action: 'select',
                    id: group['id'] as String,
                  )),
                ),
              if (_model.groups.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('Todavía no tienes grupos.'),
                ),
              const Divider(),
              if (_model.canOpenSettings)
                ListTile(
                  leading: const Icon(Icons.settings_outlined),
                  title: const Text('Configuración del grupo'),
                  onTap: () => Navigator.pop(sheet, (
                    action: 'settings',
                    id: _model.groupId,
                  )),
                ),
              if (_model.canViewReports)
                ListTile(
                  leading: const Icon(Icons.bar_chart_outlined),
                  title: const Text('Reportes'),
                  onTap: () => Navigator.pop(sheet, (
                    action: 'reports',
                    id: _model.groupId,
                  )),
                ),
              if (widget.repository != null) ...[
                ListTile(
                  leading: const Icon(Icons.group_add_outlined),
                  title: const Text('Crear grupo'),
                  onTap: () =>
                      Navigator.pop(sheet, (action: 'create', id: null)),
                ),
                ListTile(
                  leading: Transform.rotate(
                    angle: 0.96,
                    child: const Icon(Icons.link_rounded),
                  ),
                  title: const Text('Unirse a un grupo'),
                  onTap: () => Navigator.pop(sheet, (action: 'join', id: null)),
                ),
              ],
              if (_model.groupId != null && !_model.canOpenSettings)
                ListTile(
                  leading: const Icon(Icons.logout),
                  textColor: Theme.of(sheet).colorScheme.error,
                  iconColor: Theme.of(sheet).colorScheme.error,
                  title: const Text('Abandonar grupo'),
                  onTap: () => Navigator.pop(sheet, (
                    action: 'leave',
                    id: _model.groupId,
                  )),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice.action) {
      case 'select':
        if (_model.groupId != choice.id) await _model.select(choice.id);
      case 'settings':
        if (choice.id != _model.groupId || !_model.canOpenSettings) return;
        await Navigator.pushNamed(
          context,
          '/group-settings',
          arguments: choice.id,
        );
        if (mounted) await _model.load(preferredId: choice.id);
      case 'leave':
        final id = choice.id;
        final name = _groupName;
        if (id == null || id != _model.groupId || name == null) return;
        final repository = widget.repository;
        if (repository == null ||
            !await confirmGroupDeparture(context, name, repository, id) ||
            !mounted)
          return;
        final left = await _model.leave(id);
        if (!left && mounted && _model.error != null) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(_model.error!)));
        }
      case 'reports':
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => ReportsScreen(
              groupId: choice.id!,
              checkAccess: _model.refreshReportAccess,
              repository: widget.reports,
            ),
          ),
        );
      case 'create':
        await _enterGroup(create: true);
      case 'join':
        await _enterGroup(create: false);
    }
  }
}
