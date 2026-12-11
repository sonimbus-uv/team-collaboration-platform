package mx.uv.sonimbus.desktop.data.core;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.DeserializationFeature;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.PropertyNamingStrategies;
import com.fasterxml.jackson.databind.node.ObjectNode;
import com.fasterxml.jackson.databind.type.CollectionType;
import java.io.IOException;
import java.net.URI;
import java.net.URLDecoder;
import java.net.URLEncoder;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.net.http.HttpTimeoutException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.time.Duration;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import mx.uv.sonimbus.desktop.data.api.ApiConfig;
import mx.uv.sonimbus.desktop.data.api.ApiErrorKind;
import mx.uv.sonimbus.desktop.data.api.ApiException;
import mx.uv.sonimbus.desktop.data.session.Session;

public class CoreApi {

    static final String PREFIX = "/api/v1";

    private record CreateGroupRequest(String name, String description) {
    }

    private record CreateChannelRequest(String name, String type) {
    }

    private record JoinRequest(String code) {
        @Override
        public String toString() {
            return "JoinRequest[code=[REDACTED]]";
        }
    }

    private record ProfileRequest(String displayName) {
    }

    private record AuthProfileRequest(String displayName,
            @JsonInclude(JsonInclude.Include.ALWAYS) String avatarId) {
    }

    public record ContactEmail(String contactEmail, boolean contactEmailVerified, String pendingContactEmail) {
    }

    private record ContactVerification(UUID verificationAttemptId) {
    }

    private record UploadedFile(String fileId) {
    }

    public record Project(String id, String name, String description, String archivedAt,
            String createdAt, String targetDate, String finalizedAt, String deletedAt) {
        public String completionTime() {
            return finalizedAt == null ? archivedAt : finalizedAt;
        }
    }

    public enum ProjectList {
        ACTIVE(""),
        FINALIZED("?status=finalized"),
        TRASH("?status=trash");

        private final String query;

        ProjectList(String query) {
            this.query = query;
        }
    }

    public record ProjectTask(String id, String title, String description, String status,
            String assigneeId, int version, String createdBy, String createdAt, String dueDate) {
    }

    public record ProjectDraft(String name, String description, LocalDate targetDate) {
    }

    public record TaskDraft(String title, String description, LocalDate dueDate) {
    }

    public record GroupMember(String userId, String displayName, String role) {
        public GroupMember(String userId, String displayName) {
            this(userId, displayName, null);
        }
    }

    public record GroupRole(String role, Map<String, Boolean> permissions) {
        public boolean allows(String permission) {
            return permissions != null && Boolean.TRUE.equals(permissions.get(permission));
        }
    }

    public record GroupBan(String userId, String displayName, String bannedBy, String reason, String createdAt) {
    }

    public record DownloadedFile(String filename, byte[] contents) {
    }

    public record SharedAttachment(String fileId, String messageId, String channelId,
            String authorId, String authorName, String filename, String mediaType,
            long sizeBytes, String sharedAt) {
    }

    public record SharedAttachmentPage(List<SharedAttachment> data, String nextCursor) {
    }

    private final HttpClient http;
    private final String baseUrl;
    private final String authBaseUrl;
    private final Duration requestTimeout;
    private final Session session;
    private final ObjectMapper json = new ObjectMapper()
            .setPropertyNamingStrategy(PropertyNamingStrategies.SNAKE_CASE)
            .setSerializationInclusion(JsonInclude.Include.NON_NULL)
            .configure(DeserializationFeature.FAIL_ON_UNKNOWN_PROPERTIES, false);

    public CoreApi(ApiConfig config, Session session) {
        this(HttpClient.newBuilder().connectTimeout(config.connectTimeout()).build(), config, session);
    }

    CoreApi(HttpClient http, ApiConfig config, Session session) {
        this.http = http;
        this.baseUrl = config.coreBaseUrl().toString().replaceAll("/+$", "");
        this.authBaseUrl = config.authBaseUrl().toString().replaceAll("/+$", "");
        this.requestTimeout = config.requestTimeout();
        this.session = session;
    }

    public List<Group> listGroups() throws ApiException {
        return list("list-groups", send("list-groups", "GET", "/groups", null), Group.class);
    }

    public Group getGroup(String groupId) throws ApiException {
        String operation = "get-group";
        return data(operation, send(operation, "GET", "/groups/" + segment(groupId), null), Group.class);
    }

    public Group updateGroup(String groupId, Map<String, String> changes) throws ApiException {
        String operation = "update-group";
        return data(operation, send(operation, "PATCH", "/groups/" + segment(groupId), changes), Group.class);
    }

    public Group archiveGroup(String groupId) throws ApiException {
        String operation = "archive-group";
        return data(operation, send(operation, "POST", "/groups/" + segment(groupId) + "/archive", null), Group.class);
    }

    public void deleteGroup(String groupId, String confirmedName) throws ApiException {
        send("delete-group", "DELETE", "/groups/" + segment(groupId), Map.of("name", confirmedName));
    }

    public void leaveGroup(String groupId) throws ApiException {
        send("leave-group", "DELETE", "/groups/" + segment(groupId) + "/members/me", null);
    }

    public Group createGroup(String name, String description) throws ApiException {
        return data("create-group", send("create-group", "POST", "/groups",
                new CreateGroupRequest(name, description)), Group.class);
    }

    public Invitation createInvitation(String groupId) throws ApiException {
        return data("create-invitation", send("create-invitation", "POST",
                "/groups/" + segment(groupId) + "/invitations", Map.of()), Invitation.class);
    }

    public Group joinGroup(String code) throws ApiException {
        return data("join-group", send("join-group", "POST", "/invitations/join", new JoinRequest(code)),
                Group.class);
    }

    public List<Channel> listChannels(String groupId) throws ApiException {
        return list("list-channels", send("list-channels", "GET",
                "/groups/" + segment(groupId) + "/channels", null), Channel.class);
    }

    public Channel createChannel(String groupId, String name, String type) throws ApiException {
        return data("create-channel", send("create-channel", "POST",
                "/groups/" + segment(groupId) + "/channels", new CreateChannelRequest(name, type)), Channel.class);
    }

    public Channel updateChannel(Channel channel, Map<String, String> changes) throws ApiException {
        String operation = "update-channel";
        return data(operation, send(operation, "PATCH", channelPath(channel), changes), Channel.class);
    }

    public void deleteChannel(Channel channel) throws ApiException {
        send("delete-channel", "DELETE", channelPath(channel), null);
    }

    private static String channelPath(Channel channel) {
        return "/groups/" + segment(channel.groupId()) + "/channels/" + segment(channel.id());
    }

    public Message editMessage(Message message, String content) throws ApiException {
        String operation = "edit-message";
        return data(operation, send(operation, "PATCH", messagePath(message), Map.of("content", content)),
                Message.class);
    }

    public void deleteMessage(Message message, String reason) throws ApiException {
        send("delete-message", "DELETE", messagePath(message),
                reason.isBlank() ? null : Map.of("reason", reason));
    }

    public record ReactionState(String emoji, int count, boolean active) {
    }

    public ReactionState toggleReaction(Message message, String emoji) throws ApiException {
        String operation = "toggle-reaction";
        return data(operation, send(operation, "POST", messagePath(message) + "/reactions", Map.of("emoji", emoji)),
                ReactionState.class);
    }

    private static String messagePath(Message message) {
        return "/channels/" + segment(message.channelId()) + "/messages/" + segment(message.id());
    }

    public MessagePage listMessages(String channelId, String before, int limit) throws ApiException {
        String query = "?limit=" + limit + (before == null ? "" : "&before=" + segment(before));
        HttpResponse<String> response = send("list-messages", "GET",
                "/channels/" + segment(channelId) + "/messages" + query, null);
        return parse("list-messages", response.body(), MessagePage.class);
    }

    public MessagePage messagesAround(String channelId, String messageId, int limit) throws ApiException {
        var response = send("list-messages", "GET",
                "/channels/" + segment(channelId) + "/messages?limit=" + limit + "&around=" + segment(messageId),
                null);
        return parse("list-messages", response.body(), MessagePage.class);
    }

    public List<Project> listProjects(String groupId) throws ApiException {
        return listProjects(groupId, ProjectList.ACTIVE);
    }

    public List<Project> listProjects(String groupId, ProjectList scope) throws ApiException {
        String operation = "list-projects";
        String path = "/groups/" + segment(groupId) + "/projects" + scope.query;
        return list(operation, send(operation, "GET", path, null), Project.class);
    }

    public Project createProject(String groupId, String name, String description) throws ApiException {
        return createProject(groupId, new ProjectDraft(name, description, null));
    }

    public Project createProject(String groupId, ProjectDraft draft) throws ApiException {
        String operation = "create-project";
        return data(operation, send(operation, "POST", "/groups/" + segment(groupId) + "/projects",
                projectFields(draft)), Project.class);
    }

    public Project updateProject(String projectId, ProjectDraft draft) throws ApiException {
        String operation = "update-project";
        return data(operation, send(operation, "PATCH", "/projects/" + segment(projectId),
                projectFields(draft)), Project.class);
    }

    public Project finalizeProject(String projectId, boolean confirmOpenTasks) throws ApiException {
        String operation = "finalize-project";
        return data(operation, send(operation, "POST", "/projects/" + segment(projectId) + "/finalize",
                Map.of("confirm", confirmOpenTasks)), Project.class);
    }

    public void deleteProject(String projectId) throws ApiException {
        send("delete-project", "DELETE", "/projects/" + segment(projectId), null);
    }

    public Project restoreProject(String projectId, String name) throws ApiException {
        String operation = "restore-project";
        return data(operation, send(operation, "POST", "/projects/" + segment(projectId) + "/restore",
                Map.of("name", name)), Project.class);
    }

    private JsonNode projectFields(ProjectDraft draft) {
        return json.createObjectNode().put("name", draft.name()).put("description", draft.description())
                .put("target_date", dateValue(draft.targetDate()));
    }

    public List<ProjectTask> listProjectTasks(String projectId) throws ApiException {
        String operation = "list-project-tasks";
        return list(operation, send(operation, "GET", "/projects/" + segment(projectId) + "/tasks", null),
                ProjectTask.class);
    }

    public ProjectTask createProjectTask(String projectId, String title, String description) throws ApiException {
        return createProjectTask(projectId, new TaskDraft(title, description, null));
    }

    public ProjectTask createProjectTask(String projectId, TaskDraft draft) throws ApiException {
        String operation = "create-project-task";
        return data(operation, send(operation, "POST", "/projects/" + segment(projectId) + "/tasks",
                taskFields(draft)), ProjectTask.class);
    }

    public ProjectTask updateTask(ProjectTask task, TaskDraft draft) throws ApiException {
        String operation = "update-task";
        return data(operation, send(operation, "PATCH", "/tasks/" + segment(task.id()),
                taskFields(draft).put("version", task.version())), ProjectTask.class);
    }

    public void deleteTask(ProjectTask task) throws ApiException {
        send("delete-task", "DELETE", "/tasks/" + segment(task.id()), null);
    }

    private ObjectNode taskFields(TaskDraft draft) {
        return json.createObjectNode().put("title", draft.title()).put("description", draft.description())
                .put("due_date", dateValue(draft.dueDate()));
    }

    private static String dateValue(LocalDate date) {
        return date == null ? null : date.toString();
    }

    public ProjectTask changeTaskStatus(ProjectTask task, String status) throws ApiException {
        String operation = "change-task-status";
        return data(operation, send(operation, "PUT", "/tasks/" + segment(task.id()) + "/status",
                Map.of("status", status, "version", task.version())), ProjectTask.class);
    }

    public ProjectTask assignTask(ProjectTask task, String memberId) throws ApiException {
        String operation = "assign-task";
        var assignment = json.createObjectNode().put("version", task.version());
        if (memberId == null) {
            assignment.putNull("assignee_id");
        } else {
            assignment.put("assignee_id", memberId);
        }
        return data(operation, send(operation, "PUT", "/tasks/" + segment(task.id()) + "/assignee",
                assignment), ProjectTask.class);
    }

    public List<GroupMember> listGroupMembers(String groupId) throws ApiException {
        String operation = "list-group-members";
        return list(operation, send(operation, "GET", "/groups/" + segment(groupId) + "/members", null),
                GroupMember.class);
    }

    public GroupMember changeMemberRole(String groupId, String memberId, String role) throws ApiException {
        String operation = "change-member-role";
        String path = "/groups/" + segment(groupId) + "/members/" + segment(memberId);
        return data(operation, send(operation, "PATCH", path, Map.of("role", role)), GroupMember.class);
    }

    public List<GroupRole> listGroupRoles(String groupId) throws ApiException {
        String operation = "list-group-roles";
        return list(operation, send(operation, "GET", "/groups/" + segment(groupId) + "/roles", null),
                GroupRole.class);
    }

    public void expelMember(String groupId, String memberId, String reason) throws ApiException {
        moderateMember("expel", groupId, memberId, reason);
    }

    public void banMember(String groupId, String memberId, String reason) throws ApiException {
        moderateMember("ban", groupId, memberId, reason);
    }

    private void moderateMember(String action, String groupId, String memberId, String reason) throws ApiException {
        send(action + "-member", "POST", "/groups/" + segment(groupId) + "/members/" + segment(memberId)
                + "/" + action, reason.isBlank() ? Map.of() : Map.of("reason", reason));
    }

    public List<GroupBan> listGroupBans(String groupId) throws ApiException {
        String operation = "list-group-bans";
        return list(operation, send(operation, "GET", "/groups/" + segment(groupId) + "/bans", null),
                GroupBan.class);
    }

    public void unbanMember(String groupId, String memberId) throws ApiException {
        send("unban-member", "DELETE", "/groups/" + segment(groupId) + "/bans/" + segment(memberId), null);
    }

    public SharedAttachmentPage sharedAttachments(String groupId, Map<String, String> filters, String before)
            throws ApiException {
        Map<String, String> params = new LinkedHashMap<>(filters);
        if (before != null) {
            params.put("before", before);
        }
        String query = params.entrySet().stream()
                .map(entry -> segment(entry.getKey()) + "=" + segment(entry.getValue()))
                .collect(java.util.stream.Collectors.joining("&"));
        var response = send("shared-files", "GET", "/groups/" + segment(groupId) + "/files"
                + (query.isEmpty() ? "" : "?" + query), null);
        return parse("shared-files", response.body(), SharedAttachmentPage.class);
    }

    public Map<String, SharedAttachment> describeMessageAttachments(String groupId, String channelId,
            List<Message> messages) throws ApiException {
        Map<String, String> expected = new HashMap<>();
        LocalDate from = LocalDate.MAX;
        LocalDate to = LocalDate.MIN;
        for (Message message : messages) {
            if (message.fileId() == null || message.deleted()) {
                continue;
            }
            expected.put(message.id(), message.fileId());
            LocalDate sentOn = LocalDate.ofInstant(message.createdInstant(), ZoneOffset.UTC);
            if (sentOn.isBefore(from)) {
                from = sentOn;
            }
            if (sentOn.isAfter(to)) {
                to = sentOn;
            }
        }
        if (expected.isEmpty()) {
            return Map.of();
        }

        Map<String, String> filters = Map.of("channel_id", channelId, "from", from.toString(), "to", to.toString());
        Map<String, SharedAttachment> details = new HashMap<>();
        Set<String> cursors = new HashSet<>();
        String before = null;
        do {
            SharedAttachmentPage page = sharedAttachments(groupId, filters, before);
            for (SharedAttachment attachment : page.data()) {
                if (attachment.fileId().equals(expected.get(attachment.messageId()))) {
                    details.put(attachment.messageId(), attachment);
                }
            }
            before = page.nextCursor();
        } while (details.size() < expected.size() && before != null && cursors.add(before));
        return Map.copyOf(details);
    }

    public String uploadFile(String channelId, Path file) throws ApiException {
        String operation = "upload-file";
        String filename = file.getFileName().toString();
        String boundary = UUID.randomUUID().toString();
        String header = "--" + boundary + "\r\n"
                + "Content-Disposition: form-data; name=\"file\"; filename=\"" + filename + "\"\r\n"
                + "Content-Type: application/octet-stream\r\n\r\n";

        if (filename.contains("\"") || filename.chars().anyMatch(Character::isISOControl)) {
            throw new ApiException(ApiErrorKind.UNEXPECTED, operation, null);
        }
        HttpRequest.BodyPublisher publisher;
        try {
            publisher = HttpRequest.BodyPublishers.concat(
                    HttpRequest.BodyPublishers.ofString(header),
                    HttpRequest.BodyPublishers.ofFile(file),
                    HttpRequest.BodyPublishers.ofString("\r\n--" + boundary + "--\r\n"));
        } catch (IOException error) {
            throw new ApiException(ApiErrorKind.UNEXPECTED, operation, error);
        }

        var response = transfer(operation, "/channels/" + segment(channelId) + "/files", "POST",
                publisher, "multipart/form-data; boundary=" + boundary, HttpResponse.BodyHandlers.ofString());
        return data(operation, response, UploadedFile.class).fileId();
    }

    public DownloadedFile downloadFile(String fileId) throws ApiException {
        var response = transfer("download-file", "/files/" + segment(fileId), "GET",
                HttpRequest.BodyPublishers.noBody(), null, HttpResponse.BodyHandlers.ofByteArray());
        String filename = response.headers().firstValue("Content-Disposition")
                .filter(value -> value.startsWith("attachment; filename*=UTF-8''"))
                .map(value -> URLDecoder.decode(value.substring("attachment; filename*=UTF-8''".length()),
                        StandardCharsets.UTF_8))
                .orElse("archivo");
        return new DownloadedFile(Path.of(filename).getFileName().toString(), response.body());
    }

    private <T> HttpResponse<T> transfer(String operation, String path, String method,
            HttpRequest.BodyPublisher publisher, String contentType, HttpResponse.BodyHandler<T> handler)
            throws ApiException {
        String token = session.accessToken();
        HttpResponse<T> response = executeTransfer(operation, path, method, publisher, contentType, handler, token);
        if (response.statusCode() == 401) {
            response = executeTransfer(operation, path, method, publisher, contentType, handler,
                    session.renewAfterRejection(token));
        }
        int status = response.statusCode();
        if (status / 100 != 2) {
            throw new ApiException(new ApiException.ResponseDetails(status, null, null),
                    classify(status, null), operation);
        }
        return response;
    }

    private <T> HttpResponse<T> executeTransfer(String operation, String path, String method,
            HttpRequest.BodyPublisher publisher, String contentType, HttpResponse.BodyHandler<T> handler,
            String token) throws ApiException {
        HttpRequest.Builder request = HttpRequest.newBuilder(URI.create(authBaseUrl + PREFIX + path))
                .timeout(Duration.ofSeconds(65))
                .header("Authorization", "Bearer " + token)
                .method(method, publisher);
        if (contentType != null) {
            request.header("Content-Type", contentType);
        }
        try {
            return http.send(request.build(), handler);
        } catch (HttpTimeoutException error) {
            throw new ApiException(ApiErrorKind.TIMEOUT, operation, error);
        } catch (IOException error) {
            throw new ApiException(ApiErrorKind.NETWORK, operation, error);
        } catch (InterruptedException error) {
            Thread.currentThread().interrupt();
            throw new ApiException(ApiErrorKind.NETWORK, operation, error);
        }
    }

    public VoiceToken createVoiceToken(String channelId) throws ApiException {
        return data("create-voice-token", send("create-voice-token", "POST",
                "/channels/" + segment(channelId) + "/voice-token", null), VoiceToken.class);
    }

    public Optional<Profile> myProfile() throws ApiException {
        try {
            return Optional.of(data("get-profile", send("get-profile", "GET", "/me/profile", null), Profile.class));
        } catch (ApiException e) {
            if (e.kind() == ApiErrorKind.NOT_FOUND) {
                return Optional.empty();
            }
            throw e;
        }
    }

    public Profile saveDisplayName(String displayName) throws ApiException {
        return data("put-profile", send("put-profile", "PUT", "/me/profile", new ProfileRequest(displayName)),
                Profile.class);
    }

    public Optional<Profile> myAuthProfile() throws ApiException {
        Profile profile = parse("get-auth-profile",
                sendTo(authBaseUrl, "get-auth-profile", "GET", "/auth/profile", null).body(),
                Profile.class);
        return profile.displayName() == null ? Optional.empty() : Optional.of(profile);
    }

    public Profile saveAuthProfile(String displayName, String avatarId) throws ApiException {
        return parse("put-auth-profile",
                sendTo(authBaseUrl, "put-auth-profile", "PUT", "/auth/profile",
                        new AuthProfileRequest(displayName, avatarId)).body(), Profile.class);
    }

    public ContactEmail authContactEmail() throws ApiException {
        return parse("get-contact-email",
                sendTo(authBaseUrl, "get-contact-email", "GET", "/auth/contact-email", null).body(),
                ContactEmail.class);
    }

    public Optional<UUID> requestContactCode(String email) throws ApiException {
        var response = sendTo(authBaseUrl, "request-contact-code", "POST",
                "/auth/contact-email/verification-attempts", Map.of("email", email));
        if (response.statusCode() == 204) {
            return Optional.empty();
        }
        return Optional.of(contactAttempt("request-contact-code", response.body()));
    }

    public UUID resendContactCode(UUID attemptId) throws ApiException {
        var response = sendTo(authBaseUrl, "resend-contact-code", "POST",
                "/auth/contact-email/verification-resends", Map.of("verification_attempt_id", attemptId));
        return contactAttempt("resend-contact-code", response.body());
    }

    public void verifyContactCode(UUID attemptId, String code) throws ApiException {
        sendTo(authBaseUrl, "verify-contact-code", "POST", "/auth/contact-email/verify",
                Map.of("verification_attempt_id", attemptId, "code", code));
    }

    private UUID contactAttempt(String operation, String body) throws ApiException {
        UUID id = parse(operation, body, ContactVerification.class).verificationAttemptId();
        if (id == null) {
            throw new ApiException(ApiErrorKind.UNEXPECTED, operation, null);
        }
        return id;
    }

    private HttpResponse<String> send(String operation, String method, String path, Object body)
            throws ApiException {
        return sendTo(baseUrl, operation, method, path, body);
    }

    private HttpResponse<String> sendTo(String origin, String operation, String method, String path, Object body)
            throws ApiException {
        String token = session.accessToken();
        HttpResponse<String> response = execute(origin, operation, method, path, body, token);
        if (response.statusCode() == 401) {
            response = execute(origin, operation, method, path, body, session.renewAfterRejection(token));
        }
        int status = response.statusCode();
        if (status / 100 != 2) {
            Duration retryAfter = response.headers().firstValue("Retry-After")
                    .map(CoreApi::parseSeconds)
                    .orElse(null);
            String problem = problemType(response.body());
            throw new ApiException(new ApiException.ResponseDetails(status, retryAfter, problem),
                    classify(status, problem), operation);
        }
        return response;
    }

    private HttpResponse<String> execute(String origin, String operation, String method, String path, Object body, String token)
            throws ApiException {
        HttpRequest.BodyPublisher publisher;
        try {
            publisher = body == null
                    ? HttpRequest.BodyPublishers.noBody()
                    : HttpRequest.BodyPublishers.ofString(json.writeValueAsString(body));
        } catch (JsonProcessingException e) {
            throw new ApiException(ApiErrorKind.UNEXPECTED, operation, null);
        }
        HttpRequest.Builder request = HttpRequest.newBuilder(URI.create(origin + PREFIX + path))
                .timeout(requestTimeout)
                .header("Accept", "application/json")
                .header("Authorization", "Bearer " + token)
                .method(method, publisher);
        if (body != null) {
            request.header("Content-Type", "application/json");
        }
        try {
            return http.send(request.build(), HttpResponse.BodyHandlers.ofString());
        } catch (HttpTimeoutException e) {
            throw new ApiException(ApiErrorKind.TIMEOUT, operation, e);
        } catch (IOException e) {
            throw new ApiException(ApiErrorKind.NETWORK, operation, e);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new ApiException(ApiErrorKind.NETWORK, operation, e);
        }
    }

    static ApiErrorKind classify(int status, String type) {
        return switch (type == null ? "" : type) {
            case "/problems/invitation-invalid" -> ApiErrorKind.INVALID_INVITATION;
            case "/problems/banned" -> ApiErrorKind.BANNED;
            default -> switch (status) {
                case 400, 422 -> ApiErrorKind.VALIDATION;
                case 401 -> ApiErrorKind.UNAUTHORIZED;
                case 403 -> ApiErrorKind.FORBIDDEN;
                case 404 -> ApiErrorKind.NOT_FOUND;
                case 409 -> ApiErrorKind.CONFLICT;
                case 429 -> ApiErrorKind.RATE_LIMITED;
                case 500 -> ApiErrorKind.SERVER;
                case 502, 503, 504 -> ApiErrorKind.UNAVAILABLE;
                default -> ApiErrorKind.UNEXPECTED;
            };
        };
    }

    private String problemType(String body) {
        try {
            JsonNode type = json.readTree(body).path("type");
            return type.isTextual() ? type.asText() : null;
        } catch (JsonProcessingException | IllegalArgumentException e) {
            return null;
        }
    }

    private <T> T data(String operation, HttpResponse<String> response, Class<T> type) throws ApiException {
        try {
            return json.treeToValue(json.readTree(response.body()).path("data"), type);
        } catch (JsonProcessingException | IllegalArgumentException e) {
            throw new ApiException(ApiErrorKind.UNEXPECTED, operation, null);
        }
    }

    private <T> List<T> list(String operation, HttpResponse<String> response, Class<T> type) throws ApiException {
        CollectionType listType = json.getTypeFactory().constructCollectionType(List.class, type);
        try {
            return json.readValue(json.readTree(response.body()).path("data").traverse(json), listType);
        } catch (IOException | IllegalArgumentException e) {
            throw new ApiException(ApiErrorKind.UNEXPECTED, operation, null);
        }
    }

    private <T> T parse(String operation, String body, Class<T> type) throws ApiException {
        try {
            return json.readValue(body, type);
        } catch (JsonProcessingException e) {
            throw new ApiException(ApiErrorKind.UNEXPECTED, operation, null);
        }
    }

    private static String segment(String value) {
        return URLEncoder.encode(value, StandardCharsets.UTF_8);
    }

    private static Duration parseSeconds(String value) {
        try {
            return Duration.ofSeconds(Math.max(0, Long.parseLong(value.strip())));
        } catch (NumberFormatException e) {
            return null;
        }
    }
}
