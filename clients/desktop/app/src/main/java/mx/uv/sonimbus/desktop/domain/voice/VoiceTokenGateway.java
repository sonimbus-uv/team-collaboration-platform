package mx.uv.sonimbus.desktop.domain.voice;

public interface VoiceTokenGateway {

    VoiceCredentials issue(String channelId) throws VoiceException;
}
