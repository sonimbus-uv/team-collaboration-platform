package mx.uv.sonimbus.desktop.domain.voice;

public class VoiceException extends Exception {

    private final VoiceError error;

    public VoiceException(VoiceError error) {
        super(error.name());
        this.error = error;
    }

    public VoiceException(VoiceError error, Throwable cause) {
        super(error.name(), cause);
        this.error = error;
    }

    public VoiceError error() {
        return error;
    }
}
