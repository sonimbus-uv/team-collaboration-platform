package mx.uv.sonimbus.desktop.domain.reports;

public enum ReportExportFormat {
    PDF("pdf", "application/pdf"),
    CSV("csv", "text/csv");

    private final String extension;
    private final String mediaType;

    ReportExportFormat(String extension, String mediaType) {
        this.extension = extension;
        this.mediaType = mediaType;
    }

    public String extension() {
        return extension;
    }

    public String mediaType() {
        return mediaType;
    }
}
