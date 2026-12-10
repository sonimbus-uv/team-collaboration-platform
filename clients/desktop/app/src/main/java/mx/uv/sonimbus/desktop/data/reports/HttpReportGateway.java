package mx.uv.sonimbus.desktop.data.reports;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.DateTimeException;
import java.time.Duration;
import java.util.Locale;
import java.util.UUID;
import java.util.logging.Logger;
import mx.uv.sonimbus.desktop.data.api.ApiConfig;
import mx.uv.sonimbus.desktop.data.api.ApiException;
import mx.uv.sonimbus.desktop.data.session.Session;
import mx.uv.sonimbus.desktop.domain.reports.Report;
import mx.uv.sonimbus.desktop.domain.reports.ReportException;
import mx.uv.sonimbus.desktop.domain.reports.ReportException.Reason;
import mx.uv.sonimbus.desktop.domain.reports.ReportExportFormat;
import mx.uv.sonimbus.desktop.domain.reports.ReportGateway;
import mx.uv.sonimbus.desktop.domain.reports.ReportPeriod;
import mx.uv.sonimbus.desktop.domain.reports.ReportSnapshot;
import mx.uv.sonimbus.desktop.domain.reports.ReportType;

public final class HttpReportGateway implements ReportGateway {

    private static final Logger LOGGER = Logger.getLogger(HttpReportGateway.class.getName());
    private static final String SNAPSHOT_HEADER = "X-Report-Snapshot";

    private final HttpClient http;
    private final Session session;
    private final String base;
    private final Duration timeout;
    private final ObjectMapper json = new ObjectMapper();

    public HttpReportGateway(ApiConfig config, Session session) {
        this(HttpClient.newBuilder().connectTimeout(config.connectTimeout()).build(), config, session);
    }

    HttpReportGateway(HttpClient http, ApiConfig config, Session session) {
        this.http = http;
        this.session = session;
        this.base = config.reportsBaseUrl().toString().replaceAll("/+$", "");
        this.timeout = config.requestTimeout();
    }

    @Override
    public ReportSnapshot query(UUID groupId, ReportType type, ReportPeriod period) throws ReportException {
        String operation = "query-report";
        String url = path(groupId, type) + "?start_date=" + period.start() + "&end_date=" + period.end();
        HttpRequest.Builder request = request(url, "application/json").GET();
        HttpResponse<byte[]> response = send(operation, request);

        try {
            JsonNode document = json.readTree(response.body());
            if (document == null || !document.isObject()) {
                throw new IllegalArgumentException("Expected a report object");
            }
            Report report = ReportPayloads.decode(type, document);
            if (!period.equals(report.period())) {
                throw new IllegalArgumentException("Report period differs from the request");
            }
            String snapshot = response.headers().firstValue(SNAPSHOT_HEADER).orElse(null);
            return new ReportSnapshot(groupId, type, report, snapshot);
        } catch (IOException | DateTimeException | IllegalArgumentException error) {
            throw failure(operation, Reason.INVALID_RESPONSE, response, error);
        }
    }

    @Override
    public byte[] export(ReportSnapshot snapshot, ReportExportFormat format) throws ReportException {
        String operation = "export-report";
        String url = path(snapshot.groupId(), snapshot.type()) + "/export/" + format.extension();
        HttpRequest.Builder request = request(url, format.mediaType())
                .header(SNAPSHOT_HEADER, snapshot.token())
                .POST(HttpRequest.BodyPublishers.noBody());
        HttpResponse<byte[]> response = send(operation, request);
        String contentType = response.headers().firstValue("Content-Type").orElse("");
        String mediaType = contentType.split(";", 2)[0].strip();
        if (!format.mediaType().equalsIgnoreCase(mediaType) || response.body().length == 0) {
            throw failure(operation, Reason.INVALID_RESPONSE, response, null);
        }
        return response.body();
    }

    private String path(UUID groupId, ReportType type) {
        return base + "/api/v1/groups/" + groupId + "/reports/" + type.name().toLowerCase(Locale.ROOT);
    }

    private HttpRequest.Builder request(String url, String accept) {
        return HttpRequest.newBuilder(URI.create(url)).timeout(timeout).header("Accept", accept);
    }

    private HttpResponse<byte[]> send(String operation, HttpRequest.Builder request) throws ReportException {
        HttpResponse<byte[]> response = null;
        try {
            String token = session.accessToken();
            response = exchange(request, token);
            if (response.statusCode() == 401) {
                response = exchange(request, session.renewAfterRejection(token));
            }
        } catch (ApiException error) {
            Reason reason = switch (error.kind()) {
                case UNAUTHORIZED, INVALID_CREDENTIALS -> Reason.UNAUTHORIZED;
                case NETWORK, TIMEOUT -> Reason.CONNECTION;
                case RATE_LIMITED -> Reason.RATE_LIMITED;
                default -> Reason.UNAVAILABLE;
            };
            throw failure(operation, reason, response, error);
        } catch (IOException error) {
            throw failure(operation, Reason.CONNECTION, response, error);
        } catch (InterruptedException error) {
            Thread.currentThread().interrupt();
            throw failure(operation, Reason.CONNECTION, response, error);
        }

        if (response.statusCode() != 200) {
            throw failure(operation, classify(response), response, null);
        }
        return response;
    }

    private HttpResponse<byte[]> exchange(HttpRequest.Builder request, String token)
            throws IOException, InterruptedException {
        return http.send(request.setHeader("Authorization", "Bearer " + token).build(),
                HttpResponse.BodyHandlers.ofByteArray());
    }

    private Reason classify(HttpResponse<byte[]> response) {
        return switch (response.statusCode()) {
            case 400 -> badRequest(response.body());
            case 401 -> Reason.UNAUTHORIZED;
            case 403 -> Reason.FORBIDDEN;
            case 429 -> Reason.RATE_LIMITED;
            case 404, 500, 502, 503, 504 -> Reason.UNAVAILABLE;
            default -> Reason.INVALID_RESPONSE;
        };
    }

    private Reason badRequest(byte[] body) {
        try {
            JsonNode problem = json.readTree(body);
            if (problem == null) {
                return Reason.INVALID_RESPONSE;
            }
            return switch (problem.path("type").asText()) {
                case "/problems/invalid-report-snapshot" -> Reason.INVALID_SNAPSHOT;
                case "/problems/invalid-period" -> Reason.INVALID_PERIOD;
                default -> Reason.INVALID_RESPONSE;
            };
        } catch (IOException error) {
            return Reason.INVALID_RESPONSE;
        }
    }

    private static ReportException failure(String operation, Reason reason, HttpResponse<?> response,
                                           Throwable cause) {
        String requestId = response == null ? null : response.headers().firstValue("X-Request-Id")
                .filter(value -> value.matches("[a-zA-Z0-9_-]{1,128}")).orElse(null);
        int status = response == null ? 0 : response.statusCode();
        LOGGER.warning(() -> "operation=" + operation + " reason=" + reason + " status=" + status
                + " request_id=" + requestId + " error_type="
                + (cause == null ? "none" : cause.getClass().getSimpleName()));
        return new ReportException(reason, requestId, cause);
    }
}
