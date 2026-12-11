package mx.uv.sonimbus.desktop.data.core;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicInteger;
import mx.uv.sonimbus.desktop.data.api.ApiConfig;
import mx.uv.sonimbus.desktop.data.api.ApiErrorKind;
import mx.uv.sonimbus.desktop.data.api.ApiException;
import mx.uv.sonimbus.desktop.data.session.Session;
import mx.uv.sonimbus.desktop.domain.session.AuthenticationGateway;
import mx.uv.sonimbus.desktop.domain.session.SessionService;
import mx.uv.sonimbus.desktop.domain.session.SessionTokens;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

class CoreApiTest {

    private static final String GROUP = """
            {"id":"g1","name":"Equipo","description":null,"image_id":null,"created_by":"u1",\
            "role":"admin","archived_at":null,"created_at":"2026-10-29T12:00:00Z"}""";

    private HttpServer server;
    private CoreApi api;
    private final List<String> authorizations = new ArrayList<>();
    private final AtomicInteger refreshes = new AtomicInteger();
    private String requestMethod;
    private String requestPath;
    private String requestQuery;
    private String requestBody;

    @BeforeEach
    void start() throws Exception {
        server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.start();
        Instant now = Instant.parse("2026-10-29T12:00:00Z");
        SessionTokens.Identity identity = new SessionTokens.Identity(UUID.randomUUID(), UUID.randomUUID());
        AuthenticationGateway gateway = org.mockito.Mockito.mock(AuthenticationGateway.class);
        org.mockito.Mockito.when(gateway.refresh("refresh-old")).thenAnswer(call -> {
            refreshes.incrementAndGet();
            return new SessionTokens(new SessionTokens.AccessToken("access-new", now.plusSeconds(900)),
                    "refresh-new", identity, now.plusSeconds(3600));
        });
        SessionService sessions = new SessionService(gateway, Clock.fixed(now, ZoneOffset.UTC));
        sessions.signInFederated(new SessionTokens(
                new SessionTokens.AccessToken("access-old", now.plusSeconds(900)),
                "refresh-old", identity, now.plusSeconds(3600)));
        Session session = new Session(sessions, () -> { });
        URI base = URI.create("http://127.0.0.1:" + server.getAddress().getPort());
        api = new CoreApi(ApiConfig.withUrls(URI.create("http://auth.invalid"), base), session);
    }

    @AfterEach
    void stop() {
        server.stop(0);
    }

    @Test
    void listGroupsSendsBearerAndReadsData() throws ApiException {
        respond(200, "{\"data\":[" + GROUP + "]}");

        List<Group> groups = api.listGroups();

        assertEquals("GET", requestMethod);
        assertEquals("/api/v1/groups", requestPath);
        assertEquals(List.of("Bearer access-old"), authorizations);
        assertEquals("Equipo", groups.get(0).name());
        assertTrue(groups.get(0).isAdmin());
    }

    @Test
    void rejectedTokenIsRenewedAndRetriedOnce() throws ApiException {
        server.createContext("/", exchange -> {
            String auth = exchange.getRequestHeaders().getFirst("Authorization");
            send(exchange, auth.endsWith("access-old") ? 401 : 200,
                    auth.endsWith("access-old") ? problem("unauthorized", 401) : "{\"data\":[]}");
        });

        assertEquals(List.of(), api.listGroups());
        assertEquals(List.of("Bearer access-old", "Bearer access-new"), authorizations);
        assertEquals(1, refreshes.get());
    }

    @Test
    void createGroupOmitsMissingDescription() throws ApiException {
        respond(201, "{\"data\":" + GROUP + "}");

        api.createGroup("Equipo", null);

        assertEquals("POST", requestMethod);
        assertEquals("{\"name\":\"Equipo\"}", requestBody);
    }

    @Test
    void groupDetailsAndMutationsUseTheGroupRouteAndExactDeleteName() throws ApiException {
        respond(200, "{\"data\":" + GROUP + "}");

        assertEquals("Equipo", api.getGroup("g1").name());
        assertEquals("GET", requestMethod);
        assertEquals("/api/v1/groups/g1", requestPath);

        api.updateGroup("g1", Map.of("description", ""));
        assertEquals("PATCH", requestMethod);
        assertEquals("/api/v1/groups/g1", requestPath);
        assertEquals("{\"description\":\"\"}", requestBody);

        api.archiveGroup("g1");
        assertEquals("POST", requestMethod);
        assertEquals("/api/v1/groups/g1/archive", requestPath);
        assertEquals("", requestBody);

        respond(204, "");
        api.deleteGroup("g1", "Equipo");
        assertEquals("DELETE", requestMethod);
        assertEquals("/api/v1/groups/g1", requestPath);
        assertEquals("{\"name\":\"Equipo\"}", requestBody);

        api.leaveGroup("g1");
        assertEquals("DELETE", requestMethod);
        assertEquals("/api/v1/groups/g1/members/me", requestPath);
    }

    @Test
    void channelMutationsUseTheRouteNestedUnderItsGroup() throws ApiException {
        respond(200, "{\"data\":{\"id\":\"c1\",\"group_id\":\"g1\",\"name\":\"anuncios\",\"type\":\"text\"}}");
        Channel previous = new Channel("c1", "g1", "general", null, "text", "member", null);

        assertEquals("anuncios", api.updateChannel(previous, Map.of("name", "anuncios")).name());
        assertEquals("PATCH", requestMethod);
        assertEquals("/api/v1/groups/g1/channels/c1", requestPath);
        assertEquals("{\"name\":\"anuncios\"}", requestBody);

        respond(204, "");
        api.deleteChannel(previous);
        assertEquals("DELETE", requestMethod);
        assertEquals("/api/v1/groups/g1/channels/c1", requestPath);
    }

    @Test
    void messageMutationsUseTheirChannelAndReadTheReactionState() throws ApiException {
        Message previous = new Message("m1", "c1", "u1", null, "k1", "Hola", null, null,
                "2026-10-29T12:00:00Z", null, false);
        respond(200, """
                {"data":{"id":"m1","content":"Editado","reactions":[{"emoji":"👍","count":2,"reacted_by_me":true}]}}
                """);

        Message edited = api.editMessage(previous, "Editado");
        assertEquals("Editado", edited.content());
        assertEquals(List.of(new Message.Reaction("👍", 2, true)), edited.reactions());
        assertEquals("PATCH", requestMethod);
        assertEquals("/api/v1/channels/c1/messages/m1", requestPath);
        assertEquals("{\"content\":\"Editado\"}", requestBody);

        respond(200, "{\"data\":{\"emoji\":\"👍\",\"count\":1,\"active\":false}}");
        assertEquals(new CoreApi.ReactionState("👍", 1, false), api.toggleReaction(previous, "👍"));
        assertEquals("POST", requestMethod);
        assertEquals("/api/v1/channels/c1/messages/m1/reactions", requestPath);
        assertEquals("{\"emoji\":\"👍\"}", requestBody);

        respond(204, "");
        api.deleteMessage(previous, "Motivo de prueba");
        assertEquals("DELETE", requestMethod);
        assertEquals("/api/v1/channels/c1/messages/m1", requestPath);
        assertEquals("{\"reason\":\"Motivo de prueba\"}", requestBody);
        api.deleteMessage(previous, "");
        assertEquals("", requestBody);
    }

    @Test
    void projectAndTaskCreationUseGroupAndProjectRoutes() throws ApiException {
        server.createContext("/api/v1/groups/g1/projects", exchange ->
                send(exchange, 201, "{\"data\":{\"id\":\"p1\",\"name\":\"Proyecto\"}}"));
        server.createContext("/api/v1/projects/p1/tasks", exchange ->
                send(exchange, 201, "{\"data\":{\"id\":\"t1\",\"title\":\"Tarea\",\"status\":\"pending\",\"version\":1}}"));
        server.createContext("/api/v1/tasks/t1/status", exchange ->
                send(exchange, 200, "{\"data\":{\"id\":\"t1\",\"status\":\"done\",\"version\":2}}"));

        CoreApi.Project project = api.createProject("g1", "Proyecto", "");
        assertEquals("POST", requestMethod);
        assertTrue(requestBody.contains("\"name\":\"Proyecto\""));
        CoreApi.ProjectTask task = api.createProjectTask(project.id(), "Tarea", "");
        assertEquals("POST", requestMethod);
        assertTrue(requestBody.contains("\"title\":\"Tarea\""));
        assertEquals("done", api.changeTaskStatus(task, "done").status());
        assertEquals("PUT", requestMethod);
        assertTrue(requestBody.contains("\"version\":1"));
    }

    @Test
    void editsProjectAndTaskWithDatesAndUsesTheCurrentTaskVersion() throws ApiException {
        respond(200, """
                {"data":{"id":"p1","name":"Proyecto editado","target_date":"2026-12-18",
                         "created_at":"2026-12-11T12:00:00Z"}}
                """);
        var draft = new CoreApi.ProjectDraft("Proyecto editado", "", LocalDate.of(2026, 12, 18));

        var project = api.updateProject("p1", draft);

        assertEquals("PATCH", requestMethod);
        assertEquals("/api/v1/projects/p1", requestPath);
        assertEquals("2026-12-11T12:00:00Z", project.createdAt());
        assertTrue(requestBody.contains("\"target_date\":\"2026-12-18\""));

        respond(200, "{\"data\":{\"id\":\"t1\",\"title\":\"Tarea editada\",\"version\":3}}");
        var task = new CoreApi.ProjectTask("t1", "Tarea", null, "pending", null, 2, null, null, "2026-12-17");
        var updated = api.updateTask(task, new CoreApi.TaskDraft("Tarea editada", "Nueva descripción", null));

        assertEquals("PATCH", requestMethod);
        assertEquals("/api/v1/tasks/t1", requestPath);
        assertTrue(requestBody.contains("\"due_date\":null"));
        assertTrue(requestBody.contains("\"version\":2"));
        assertEquals(3, updated.version());

        respond(204, "");
        api.deleteTask(task);
        assertEquals("DELETE", requestMethod);
        assertEquals("/api/v1/tasks/t1", requestPath);
    }

    @Test
    void listsFinalizedAndDeletedProjectsAndUsesProjectLifecycleRoutes() throws ApiException {
        respond(200, "{\"data\":[]}");
        api.listProjects("g1", CoreApi.ProjectList.FINALIZED);
        assertEquals("/api/v1/groups/g1/projects", requestPath);
        assertEquals("status=finalized", requestQuery);
        api.listProjects("g1", CoreApi.ProjectList.TRASH);
        assertEquals("status=trash", requestQuery);

        respond(200, "{\"data\":{\"id\":\"p1\",\"finalized_at\":\"2026-12-11T12:00:00Z\"}}");
        var finalized = api.finalizeProject("p1", true);
        assertEquals("POST", requestMethod);
        assertEquals("/api/v1/projects/p1/finalize", requestPath);
        assertEquals("{\"confirm\":true}", requestBody);
        assertEquals("2026-12-11T12:00:00Z", finalized.completionTime());

        respond(204, "");
        api.deleteProject("p1");
        assertEquals("DELETE", requestMethod);
        assertEquals("/api/v1/projects/p1", requestPath);

        respond(200, "{\"data\":{\"id\":\"p1\",\"deleted_at\":null}}");
        var restored = api.restoreProject("p1", "Otro nombre");
        assertEquals("POST", requestMethod);
        assertEquals("/api/v1/projects/p1/restore", requestPath);
        assertEquals("{\"name\":\"Otro nombre\"}", requestBody);
        assertNull(restored.deletedAt());
    }

    @Test
    void messageAttachmentLookupContinuesAcrossPagesAndMatchesMessageAndFile() throws ApiException {
        server.createContext("/api/v1/groups/g1/files", exchange -> {
            if (exchange.getRequestURI().getRawQuery().contains("before=more")) {
                send(exchange, 200, """
                        {"data":[{"message_id":"m1","file_id":"f1","filename":"informe.pdf",
                                  "media_type":"application/pdf","size_bytes":124}],"next_cursor":null}
                        """);
            } else {
                send(exchange, 200, """
                        {"data":[{"message_id":"m1","file_id":"other","filename":"otro.pdf"}],"next_cursor":"more"}
                        """);
            }
        });
        Message message = new Message("m1", "c1", "u1", null, "client", "", null, "f1",
                "2026-12-09T00:10:00Z", null, false);

        var result = api.describeMessageAttachments("g1", "c1", List.of(message));

        assertEquals("informe.pdf", result.get("m1").filename());
        assertEquals("application/pdf", result.get("m1").mediaType());
        assertTrue(requestQuery.contains("channel_id=c1"));
        assertTrue(requestQuery.contains("from=2026-12-09"));
    }

    @Test
    void assignmentSendsSelectedMemberAndClearsWithExplicitNull() throws ApiException {
        respond(200, "{\"data\":{\"id\":\"t1\",\"version\":3,\"assignee_id\":\"m1\"}}");
        var task = new CoreApi.ProjectTask("t1", "Tarea", null, "pending", null, 2, null, null, null);

        CoreApi.ProjectTask assigned = api.assignTask(task, "m1");
        assertEquals("/api/v1/tasks/t1/assignee", requestPath);
        assertEquals("PUT", requestMethod);
        assertTrue(requestBody.contains("\"assignee_id\":\"m1\""));
        assertTrue(requestBody.contains("\"version\":2"));

        api.assignTask(assigned, null);
        assertTrue(requestBody.contains("\"assignee_id\":null"));
        assertTrue(requestBody.contains("\"version\":3"));
    }

    @Test
    void changesRoleForTheSpecifiedGroupMember() throws ApiException {
        respond(200, "{\"data\":{\"user_id\":\"u2\",\"display_name\":\"Ana\",\"role\":\"moderator\"}}");

        var updated = api.changeMemberRole("g1", "u2", "moderator");

        assertEquals("PATCH", requestMethod);
        assertEquals("/api/v1/groups/g1/members/u2", requestPath);
        assertEquals("{\"role\":\"moderator\"}", requestBody);
        assertEquals("moderator", updated.role());
    }

    @Test
    void joinErrorsAreDistinguishedByProblemType() {
        respond(422, problem("invitation-invalid", 422));
        assertEquals(ApiErrorKind.INVALID_INVITATION,
                assertThrows(ApiException.class, () -> api.joinGroup("abc")).kind());

        respond(403, problem("banned", 403));
        assertEquals(ApiErrorKind.BANNED, assertThrows(ApiException.class, () -> api.joinGroup("abc")).kind());

        respond(422, problem("validation-error", 422));
        assertEquals(ApiErrorKind.VALIDATION, assertThrows(ApiException.class, () -> api.joinGroup("abc")).kind());
    }

    @Test
    void joinSendsCodeInBodyNotInUrl() throws ApiException {
        respond(201, "{\"data\":" + GROUP + "}");

        api.joinGroup("code-secret");

        assertEquals("/api/v1/invitations/join", requestPath);
        assertEquals("{\"code\":\"code-secret\"}", requestBody);
    }

    @Test
    void missingProfileIsEmpty() throws ApiException {
        respond(404, problem("not-found", 404));

        assertTrue(api.myProfile().isEmpty());
    }

    @Test
    void messagesPageReadsCursorAndAuthor() throws ApiException {
        respond(200, """
                {"data":[{"id":"m1","channel_id":"c1","author_id":"u1",\
                "author":{"id":"u1","display_name":"Ana"},"client_message_id":"k1",\
                "content":"Hola","reply_to":null,"file_id":null,\
                "created_at":"2026-10-29T15:04:05.123456Z","edited_at":null,"deleted":false}],\
                "next_cursor":null}""");

        MessagePage page = api.listMessages("c1", "m9", 50);

        assertEquals("/api/v1/channels/c1/messages", requestPath);
        assertEquals("limit=50&before=m9", requestQuery);
        assertEquals("Ana", page.data().get(0).author().displayName());
        assertEquals("2026-10-29T15:04:05.123456Z", page.data().get(0).createdInstant().toString());
        assertNull(page.nextCursor());
    }

    @Test
    void errorsDoNotExposeServerDetail() {
        respond(500, "{\"type\":\"/problems/internal\",\"status\":500,\"detail\":\"SELECT * FROM core.groups\"}");

        ApiException e = assertThrows(ApiException.class, api::listGroups);

        assertEquals(ApiErrorKind.SERVER, e.kind());
        assertFalse(e.getMessage().contains("SELECT"), e.getMessage());
    }

    @Test
    void voiceTokenIsRequestedWithPostAndNoBody() throws ApiException {
        respond(200, "{\"data\":{\"token\":\"jwt-1\",\"url\":\"ws://192.168.33.30:7880\","
                + "\"expires_at\":\"2026-11-21T12:05:00Z\"}}");

        VoiceToken token = api.createVoiceToken("c1");

        assertEquals("POST", requestMethod);
        assertEquals("/api/v1/channels/c1/voice-token", requestPath);
        assertEquals("", requestBody);
        assertEquals("jwt-1", token.token());
        assertEquals("ws://192.168.33.30:7880", token.url());
        assertEquals(Instant.parse("2026-11-21T12:05:00Z"), token.expiresInstant());
    }

    @Test
    void voiceTokenIsNeverPrintedByToString() throws ApiException {
        respond(200, "{\"data\":{\"token\":\"jwt-secret\",\"url\":\"ws://h\","
                + "\"expires_at\":\"2026-11-21T12:05:00Z\"}}");

        assertFalse(api.createVoiceToken("c1").toString().contains("jwt-secret"));
    }

    @Test
    void voiceTokenErrorsKeepTheirStatus() {
        respond(422, problem("not-a-voice-channel", 422));

        ApiException e = assertThrows(ApiException.class, () -> api.createVoiceToken("c1"));

        assertEquals(422, e.status());
    }

    private static String problem(String type, int status) {
        return "{\"type\":\"/problems/" + type + "\",\"title\":\"x\",\"status\":" + status + "}";
    }

    private void respond(int status, String body) {
        try {
            server.removeContext("/");
        } catch (IllegalArgumentException e) {
        }
        server.createContext("/", exchange -> send(exchange, status, body));
    }

    private void send(HttpExchange exchange, int status, String body) throws IOException {
        requestMethod = exchange.getRequestMethod();
        requestPath = exchange.getRequestURI().getPath();
        requestQuery = exchange.getRequestURI().getRawQuery();
        requestBody = new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8);
        authorizations.add(exchange.getRequestHeaders().getFirst("Authorization"));
        byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
        exchange.getResponseHeaders().add("Content-Type", "application/json");
        exchange.sendResponseHeaders(status, status == 204 ? -1 : bytes.length);
        if (status != 204) {
            exchange.getResponseBody().write(bytes);
        }
        exchange.close();
    }
}
