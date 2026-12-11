import '../../data/groups/groupRepository.dart';
import '../../data/groups/groupApiClient.dart';
import 'groupOperationViewModel.dart';

class InvitationPanelViewModel extends GroupOperationViewModel {
  InvitationPanelViewModel(this._repository, this.groupId);
  final GroupRepository _repository;
  final String groupId;
  String? generatedCode;
  static const _fallback = 'No se pudo generar el código de invitación.';
  Future<bool> create() => run(() async {
    final row = await _repository.createInvitation(groupId, neverExpires: true);
    if (!row.containsKey('expires_at') ||
        row['expires_at'] != null ||
        row['max_uses'] != null) {
      throw const GroupFailure(
        'El servidor no generó un código sin caducidad ni límite de usos.',
      );
    }
    generatedCode = row['code'] as String;
  }, _fallback);
}
