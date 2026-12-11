import '../../utilities/input_validation.dart';

import '../../data/groups/groupRepository.dart';
import '../../data/groups/groupApiClient.dart';
import 'groupOperationViewModel.dart';

class CreateGroupViewModel extends GroupOperationViewModel {
  CreateGroupViewModel(this._repository);
  final GroupRepository _repository;
  Future<Map<String, dynamic>?> submit(String name, String description) async {
    Map<String, dynamic>? group;
    await run(
      () async {
        final validation =
            textError(name, field: 'Nombre del grupo', min: 2, max: 100) ??
            textError(description, field: 'Descripción', max: 500);
        if (validation != null) throw GroupFailure(validation);
        group = await _repository.createGroup(name.trim(), description.trim());
      },
      'No se pudo confirmar la creación. Revisa el listado antes de reintentar.',
    );
    return group;
  }
}
