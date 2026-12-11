package mx.uv.sonimbus.desktop.ui.voice;

import mx.uv.sonimbus.desktop.domain.voice.VoiceError;

public final class VoiceMessages {

    public static final String UNAVAILABLE = "La voz no está disponible por el momento";
    public static final String REPLACED = "Te uniste a la llamada desde otro dispositivo.";
    public static final String NO_ACCESS = "El canal de voz ya no existe o no tienes acceso.";
    public static final String ARCHIVED = "El grupo está archivado: no se puede entrar a la voz.";
    public static final String NOT_A_VOICE_CHANNEL = "Este canal no es de voz.";
    public static final String SESSION_EXPIRED = "Tu sesión terminó. Inicia sesión de nuevo.";
    public static final String UNEXPECTED = "Ocurrió un error inesperado. Intenta de nuevo.";
    public static final String MUTE = "Silenciar";
    public static final String UNMUTE = "Activar micrófono";
    public static final String MUTED = "Silenciado";
    public static final String MICROPHONE_ACTIVE = "Micrófono activo";

    public static final String CAMERA_ON = "Activar cámara";
    public static final String CAMERA_OFF = "Apagar cámara";
    public static final String CAMERA_UNAVAILABLE =
            "No se pudo usar la cámara. Revisa los permisos de cámara y cierra las aplicaciones que la estén usando.";

    private VoiceMessages() {
    }

    public static String forError(VoiceError error) {
        return switch (error) {
            case UNAVAILABLE -> UNAVAILABLE;
            case NO_ACCESS -> NO_ACCESS;
            case ARCHIVED -> ARCHIVED;
            case NOT_A_VOICE_CHANNEL -> NOT_A_VOICE_CHANNEL;
            case CAMERA_UNAVAILABLE -> CAMERA_UNAVAILABLE;
            case SESSION_EXPIRED -> SESSION_EXPIRED;
            case UNEXPECTED -> UNEXPECTED;
        };
    }
}
