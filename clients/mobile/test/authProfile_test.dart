import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/ViewModels/profile/profileViewModel.dart';
import 'package:mobile/data/auth/authApiClient.dart';
import 'package:mobile/data/auth/authRepository.dart';

class _Repository extends Fake implements AuthRepository {
  AuthProfile saved = (displayName: 'Ana', avatarId: null);
  bool offline = false;

  @override
  Future<AuthProfile> profile() async => saved;

  @override
  Future<AuthProfile> updateProfile(String name, String? avatar) async {
    if (offline) throw Exception();
    return saved = (displayName: name, avatarId: avatar);
  }
}

void main() {
  test('profile edits respect Auth validation and preserve the last saved profile on failure', () async {
    final repository = _Repository();
    final model = ProfileViewModel(repository);
    addTearDown(model.dispose);
    expect(await model.loadProfile(), isTrue);
    expect(await model.saveProfile('A\u007fB', 'wave'), isFalse);
    expect(repository.saved.displayName, 'Ana');
    expect(await model.saveProfile('  Beto  ', 'wave'), isTrue);
    expect(model.profile, (displayName: 'Beto', avatarId: 'wave'));
    repository.offline = true;
    expect(await model.saveProfile('Nuevo', null), isFalse);
    expect(model.profile, repository.saved);
    expect(model.profileBusy, isFalse);
    expect(model.profileMessage, isNotEmpty);
  });
}
