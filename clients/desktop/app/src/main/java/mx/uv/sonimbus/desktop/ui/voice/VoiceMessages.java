package mx.uv.sonimbus.desktop.ui.voice;

import mx.uv.sonimbus.desktop.domain.voice.VoiceError;

public final class VoiceMessages {

    public static final String UNAVAILABLE = "La voz no está disponible por el momento";
    public static final String NO_ACCESS = "El canal de voz ya no existe o no tienes acceso.";
    public static final String ARCHIVED = "El grupo está archivado: no se puede entrar a la voz.";
    public static final String NOT_A_VOICE_CHANNEL = "Este canal no es de voz.";
    public static final String SESSION_EXPIRED = "Tu sesión terminó. Inicia sesión de nuevo.";
    public static final String UNEXPECTED = "Ocurrió un error inesperado. Intenta de nuevo.";
    public static final String MUTE = "Silenciar";
    public static final String UNMUTE = "Activar micrófono";
    public static final String MUTED = "Silenciado";
    public static final String MICROPHONE_ACTIVE = "Micrófono activo";

    private VoiceMessages() {
    }

    public static String forError(VoiceError error) {
        return switch (error) {
            case UNAVAILABLE -> UNAVAILABLE;
            case NO_ACCESS -> NO_ACCESS;
            case ARCHIVED -> ARCHIVED;
            case NOT_A_VOICE_CHANNEL -> NOT_A_VOICE_CHANNEL;
            case SESSION_EXPIRED -> SESSION_EXPIRED;
            case UNEXPECTED -> UNEXPECTED;
        };
    }
}
