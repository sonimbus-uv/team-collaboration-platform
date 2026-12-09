import 'package:flutter/material.dart' show StringCharacters;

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
        if (name.trim().characters.length < 2)
          throw const GroupFailure(
            'Escribe al menos 2 caracteres para el nombre.',
          );
        group = await _repository.createGroup(name.trim(), description.trim());
      },
      'No se pudo confirmar la creación. Revisa el listado antes de reintentar.',
    );
    return group;
  }
}
