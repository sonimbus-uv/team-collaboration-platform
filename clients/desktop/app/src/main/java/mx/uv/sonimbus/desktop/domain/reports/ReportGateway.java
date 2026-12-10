package mx.uv.sonimbus.desktop.domain.reports;

import java.util.UUID;

public interface ReportGateway {

    ReportSnapshot query(UUID groupId, ReportType type, ReportPeriod period) throws ReportException;

    byte[] export(ReportSnapshot snapshot, ReportExportFormat format) throws ReportException;
}
