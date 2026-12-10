package mx.uv.sonimbus.desktop.data.reports;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.ConcurrentLinkedQueue;
import mx.uv.sonimbus.desktop.data.api.ApiConfig;
import mx.uv.sonimbus.desktop.data.session.Session;
import mx.uv.sonimbus.desktop.domain.reports.Report;
import mx.uv.sonimbus.desktop.domain.reports.ReportException;
import mx.uv.sonimbus.desktop.domain.reports.ReportExportFormat;
import mx.uv.sonimbus.desktop.domain.reports.ReportPeriod;
import mx.uv.sonimbus.desktop.domain.reports.ReportType;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

class HttpReportGatewayTest {

    private static final UUID GROUP = UUID.fromString("33333333-3333-4333-8333-333333333333");
    private static final UUID MEMBER = UUID.fromString("44444444-4444-4444-8444-444444444444");
    private static final ReportPeriod PERIOD = new ReportPeriod(LocalDate.of(2026, 11, 21),
            LocalDate.of(2026, 11, 22));
    private static final String REPORT_ROOT = "/api/v1/groups/" + GROUP + "/reports/";
    private static final String QUERY = "?start_date=2026-11-21&end_date=2026-11-22";
    private static final String MESSAGES = """
            {
              "start_date":"2026-11-21", "end_date":"2026-11-22", "time_zone":"America/Mexico_City",
              "collection_started_at":"2026-11-22T06:00:00Z", "total":0,
              "days":[{"date":"2026-11-21","coverage":"none","count":null},
                      {"date":"2026-11-22","coverage":"full","count":0}]
            }
            """;

    private record Request(String method, String target, String authorization, String snapshot, String accept) {
    }

    private record Reply(int status, String body, String contentType, String snapshot) {
    }

    private final ConcurrentLinkedQueue<Reply> replies = new ConcurrentLinkedQueue<>();
    private final ConcurrentLinkedQueue<Request> requests = new ConcurrentLinkedQueue<>();
    private final Session session = mock(Session.class);
    private HttpServer server;
    private HttpReportGateway reports;

    @BeforeEach
    void startServer() throws Exception {
        server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.createContext("/", this::respond);
        server.start();
        URI gateway = URI.create("http://127.0.0.1:" + server.getAddress().getPort());
        reports = new HttpReportGateway(ApiConfig.withAuthUrl(gateway), session);
        when(session.accessToken()).thenReturn("user-session");
    }

    @AfterEach
    void stopServer() {
        server.stop(0);
    }

    @Test
    void queriesTheGroupAndPreservesUncoveredDaysAndZeros() throws Exception {
        replies.add(new Reply(200, MESSAGES, "application/json", "snapshot-token"));
        var snapshot = reports.query(GROUP, ReportType.MESSAGES, PERIOD);
        var report = assertInstanceOf(Report.Messages.class, snapshot.report());
        assertNull(report.days().get(0).count());
        assertEquals(0L, report.days().get(1).count());
        assertEquals(0L, report.total());
        assertEquals("snapshot-token", snapshot.token());
        assertEquals(new Request("GET", REPORT_ROOT + "messages" + QUERY, "Bearer user-session", null,
                "application/json"), requests.remove());
    }

    @Test
    void parsesHistoricalParticipationAndTaskCounts() throws Exception {
        replies.add(new Reply(200, """
                {
                  "start_date":"2026-11-21","end_date":"2026-11-22","time_zone":"America/Mexico_City",
                  "coverage":"partial","observed_from":"2026-11-21T12:00:00Z",
                  "observed_until":"2026-11-23T06:00:00Z","unattributed_messages":1,
                  "totals":{"messages":3,"tasks_created":1,"task_status_changes":4},
                  "members":[{"user_id":"%s","messages":2,"tasks_created":1,"task_status_changes":4}]
                }
                """.formatted(MEMBER), "application/json", "participation-snapshot"));
        replies.add(new Reply(200, """
                {
                  "start_date":"2026-11-21","end_date":"2026-11-22","time_zone":"America/Mexico_City",
                  "coverage":"full","observed_until":"2026-11-23T06:00:00Z",
                  "statuses":{"pending":0,"in_progress":1,"done":2},"total":3
                }
                """, "application/json", "tasks-snapshot"));

        var participation = assertInstanceOf(Report.Participation.class,
                reports.query(GROUP, ReportType.PARTICIPATION, PERIOD).report());
        assertEquals(Report.Coverage.PARTIAL, participation.coverage());
        assertEquals(new Report.Activity(2, 1, 4), participation.members().getFirst().activity());
        assertEquals(1L, participation.unattributedMessages());

        var tasks = assertInstanceOf(Report.Tasks.class, reports.query(GROUP, ReportType.TASKS, PERIOD).report());
        assertEquals(new Report.TaskStatuses(0, 1, 2), tasks.statuses());
        assertEquals(List.of(REPORT_ROOT + "participation" + QUERY, REPORT_ROOT + "tasks" + QUERY),
                requests.stream().map(Request::target).toList());
    }

    @Test
    void exportUsesTheSameSnapshotAfterARefreshAndReturnsTheFileBytes() throws Exception {
        replies.add(new Reply(200, MESSAGES, "application/json", "snapshot-token"));
        replies.add(new Reply(401, "{}", "application/problem+json", null));
        replies.add(new Reply(200, "día,total\r\n22,0\r\n", "text/csv; charset=utf-8", null));
        when(session.renewAfterRejection("user-session")).thenReturn("renewed-session");
        var snapshot = reports.query(GROUP, ReportType.MESSAGES, PERIOD);

        assertArrayEquals("día,total\r\n22,0\r\n".getBytes(StandardCharsets.UTF_8),
                reports.export(snapshot, ReportExportFormat.CSV));

        List<Request> sent = new ArrayList<>(requests);
        var export = new Request("POST", REPORT_ROOT + "messages/export/csv", "Bearer user-session",
                "snapshot-token", "text/csv");
        assertEquals(export, sent.get(1));
        assertEquals(new Request(export.method(), export.target(), "Bearer renewed-session",
                export.snapshot(), export.accept()), sent.get(2));
        verify(session).renewAfterRejection("user-session");
    }

    @Test
    void classifiesExpiredSnapshotAndRejectedAccessWithTheRequestReference() throws Exception {
        replies.add(new Reply(200, MESSAGES, "application/json", "snapshot-token"));
        replies.add(new Reply(400, """
                {"type":"/problems/invalid-report-snapshot"}
                """, "application/problem+json", null));
        replies.add(new Reply(403, """
                {"type":"/problems/report-forbidden"}
                """, "application/problem+json", null));
        var snapshot = reports.query(GROUP, ReportType.MESSAGES, PERIOD);
        var expired = assertThrows(ReportException.class, () -> reports.export(snapshot, ReportExportFormat.PDF));
        assertEquals(ReportException.Reason.INVALID_SNAPSHOT, expired.reason());
        assertEquals("test-request-1", expired.requestId());
        assertEquals(ReportException.Reason.FORBIDDEN, assertThrows(ReportException.class,
                () -> reports.query(GROUP, ReportType.MESSAGES, PERIOD)).reason());
    }

    @Test
    void downloadsPdfBytesAndRejectsAnUnexpectedMediaType() throws Exception {
        replies.add(new Reply(200, MESSAGES, "application/json", "snapshot-token"));
        replies.add(new Reply(200, "%PDF-1.4\n", "application/pdf", null));
        replies.add(new Reply(200, "<html>proxy error</html>", "text/html", null));
        var snapshot = reports.query(GROUP, ReportType.MESSAGES, PERIOD);

        assertArrayEquals("%PDF-1.4\n".getBytes(StandardCharsets.UTF_8),
                reports.export(snapshot, ReportExportFormat.PDF));
        assertEquals(ReportException.Reason.INVALID_RESPONSE, assertThrows(ReportException.class,
                () -> reports.export(snapshot, ReportExportFormat.PDF)).reason());
        assertEquals(REPORT_ROOT + "messages/export/pdf", List.copyOf(requests).get(1).target());
    }

    private void respond(HttpExchange exchange) throws IOException {
        try (exchange) {
            requests.add(new Request(exchange.getRequestMethod(), exchange.getRequestURI().toString(),
                    exchange.getRequestHeaders().getFirst("Authorization"),
                    exchange.getRequestHeaders().getFirst("X-Report-Snapshot"),
                    exchange.getRequestHeaders().getFirst("Accept")));
            Reply reply = replies.remove();
            exchange.getResponseHeaders().set("Content-Type", reply.contentType());
            exchange.getResponseHeaders().set("X-Request-Id", "test-request-1");
            if (reply.snapshot() != null) {
                exchange.getResponseHeaders().set("X-Report-Snapshot", reply.snapshot());
            }
            byte[] body = reply.body().getBytes(StandardCharsets.UTF_8);
            exchange.sendResponseHeaders(reply.status(), body.length);
            exchange.getResponseBody().write(body);
        }
    }
}
