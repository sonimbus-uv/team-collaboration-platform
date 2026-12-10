import '../../data/core/userChannelRepository.dart';
import '../../data/groups/groupRepository.dart';
import '../groups/groupOperationViewModel.dart';

class MainMenuViewModel extends GroupOperationViewModel {
  MainMenuViewModel(this._repository, {Stream<UserChannelEvent>? events}) {
    watchGroup(events, () async {
      final previous = _selection;
      final ok = await load(preferredId: groupId);
      if (!ok && previous == _selection) {
        groups = [];
        await select(null);
      }
    });
  }
  final GroupRepository? _repository;
  String? groupId;
  List<Map<String, dynamic>> groups = [], channels = [];
  String? channelError;
  int _selection = 0;

  bool get canViewReports =>
      groupId != null &&
      groups.any((group) => group['id'] == groupId && group['role'] == 'admin');

  Future<bool> refreshReportAccess(String id) async {
    if (groupId != id || !canViewReports) return false;
    final selection = _selection;
    final updated = await _repository!.groups();
    if (selection != _selection) return false;
    groups = updated;
    if (!groups.any((group) => group['id'] == id)) {
      await select(null);
      return false;
    }
    changed();
    return canViewReports;
  }

  Future<bool> load({String? preferredId}) => run(() async {
    final repository = _repository;
    if (repository == null) return;
    final selection = _selection;
    groups = await repository.groups();
    if (selection != _selection) preferredId = groupId;
    final selected = groups.any((group) => group['id'] == preferredId)
        ? preferredId
        : groups.firstOrNull?['id'] as String?;
    await select(selected);
  }, 'No se pudieron cargar los grupos.');
  Future<void> select(String? id) async {
    final version = ++_selection;
    groupId = id;
    channels = [];
    channelError = null;
    changed();
    if (id == null) return;
    try {
      final result = await _repository!.channels(id);
      if (version == _selection) channels = result;
    } catch (_) {
      if (version == _selection)
        channelError = 'No se pudieron cargar los canales.';
    }
    changed();
  }
}
