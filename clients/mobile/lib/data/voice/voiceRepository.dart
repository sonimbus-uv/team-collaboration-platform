import 'dart:convert';

import 'voicePresence.dart';
import '../auth/authRepository.dart';
import '../groups/groupApiClient.dart';

class VoiceRepository {
  VoiceRepository(this._auth, this._core);
  final AuthRepository _auth;
  final GroupApiClient _core;

  VoicePresence presence(String channelId, void Function() changed) =>
      VoicePresence(_core.core, _auth, channelId, changed);

  Future<({String url, String token})> issueToken(String channelId) async {
    final session = await _auth.restoreSession();
    if (session == null) throw const GroupFailure('Tu sesión terminó.');
    final response = await _core.request(
      'POST',
      'channels/$channelId/voice-token',
      token: session.accessToken,
    );
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (body
        case {'data': {'url': final String url, 'token': final String token}}
        when token.isNotEmpty &&
            {'ws', 'wss'}.contains(Uri.tryParse(url)?.scheme)) {
      return (url: url, token: token);
    }
    throw const GroupFailure('Core devolvió datos de voz incompletos.');
  }
}
