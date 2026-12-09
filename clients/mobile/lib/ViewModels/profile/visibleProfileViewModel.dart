import 'package:flutter/material.dart' show StringCharacters;

import '../../data/groups/groupRepository.dart';
import '../../data/groups/groupApiClient.dart';
import '../groups/groupOperationViewModel.dart';

class VisibleProfileViewModel extends GroupOperationViewModel {
  VisibleProfileViewModel(this.repository);
  final GroupRepository repository;
  Map<String, dynamic>? profile;
  bool loaded = false;
  Future<bool> load() => run(() async {
    profile = await repository.visibleProfile();
    loaded = true;
  }, 'No se pudo consultar el perfil visible.');
  Future<bool> save(String name) => run(() async {
    name = name.trim();
    if (name.isEmpty || name.characters.length > 100)
      throw const GroupFailure('Escribe un nombre de 1 a 100 caracteres.');
    profile = await repository.saveVisibleName(name);
    loaded = true;
  }, 'No se pudo guardar el nombre visible.');
}
