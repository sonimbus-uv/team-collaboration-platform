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
        if (code.trim().isEmpty)
          throw const GroupFailure('Ingresa un código de invitación válido.');
        id = (await _repository.joinGroup(code.trim()))['id'] as String;
      },
      'No se pudo confirmar la unión. Consulta tus grupos o vuelve a intentar.',
    );
    return id;
  }
}
