package mx.uv.sonimbus.desktop.domain.reports;

public final class ReportException extends Exception {
    private static final long serialVersionUID = 1L;

    public enum Reason {
        INVALID_PERIOD,
        INVALID_SNAPSHOT,
        UNAUTHORIZED,
        FORBIDDEN,
        RATE_LIMITED,
        UNAVAILABLE,
        CONNECTION,
        INVALID_RESPONSE
    }

    private final Reason reason;
    private final String requestId;

    public ReportException(Reason reason, String requestId, Throwable cause) {
        super(reason.name(), cause);
        this.reason = reason;
        this.requestId = requestId;
    }

    public Reason reason() {
        return reason;
    }

    public String requestId() {
        return requestId;
    }
}
