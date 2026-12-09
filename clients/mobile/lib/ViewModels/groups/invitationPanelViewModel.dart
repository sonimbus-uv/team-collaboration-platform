import '../../data/groups/groupRepository.dart';
import 'groupOperationViewModel.dart';

class InvitationPanelViewModel extends GroupOperationViewModel {
  InvitationPanelViewModel(this._repository, this.groupId);
  final GroupRepository _repository;
  final String groupId;
  List<Map<String, dynamic>>? items;
  static const _fallback =
      'No se pudo confirmar la operación. Actualiza las invitaciones.';
  Future<bool> load() => run(() async {
    items = await _repository.invitations(groupId);
  }, _fallback);
  Future<bool> create(int seconds, int uses) => run(() async {
    final row = await _repository.createInvitation(
      groupId,
      seconds,
      uses == 0 ? null : uses,
    );
    items = [row, ...?items];
  }, _fallback);
  Future<bool> revoke(String id) => run(() async {
    await _repository.revokeInvitation(groupId, id);
    items = items?.where((item) => item['id'] != id).toList();
  }, _fallback);
}
