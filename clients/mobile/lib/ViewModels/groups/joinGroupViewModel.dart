import '../../data/groups/groupRepository.dart';
import '../../data/groups/groupApiClient.dart';
import 'groupOperationViewModel.dart';

class JoinGroupViewModel extends GroupOperationViewModel {
  JoinGroupViewModel(this._repository);
  final GroupRepository _repository;
  Future<String?> submit(String code) async {
    String? id;
    await run(
      () async {
        final value = code.trim();
        if (value.isEmpty)
          throw const GroupFailure('Pega el código de invitación.');
        if (value.length > 128 ||
            !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(value)) {
          throw const GroupFailure(
            'Pega un código de invitación sin espacios ni símbolos adicionales.',
          );
        }
        if (await _repository.joinGroup(value) case {
          'id': final String groupId,
        }) {
          id = groupId;
        } else {
          throw const FormatException('Missing joined group ID');
        }
      },
      'No se pudo confirmar la unión. Consulta tus grupos o vuelve a intentar.',
    );
    return id;
  }
}
