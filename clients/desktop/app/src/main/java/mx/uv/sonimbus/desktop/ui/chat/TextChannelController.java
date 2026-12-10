package mx.uv.sonimbus.desktop.ui.chat;

import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import java.util.regex.Pattern;
import javafx.application.Platform;
import javafx.collections.ListChangeListener;
import javafx.fxml.FXML;
import javafx.geometry.Side;
import javafx.scene.control.Button;
import javafx.scene.control.Label;
import javafx.scene.control.ListCell;
import javafx.scene.control.ContextMenu;
import javafx.scene.control.ListView;
import javafx.scene.control.MenuItem;
import javafx.scene.control.TextField;
import javafx.scene.control.TextFormatter;
import javafx.scene.layout.HBox;
import javafx.scene.layout.FlowPane;
import javafx.scene.layout.VBox;
import javafx.scene.image.Image;
import javafx.scene.image.ImageView;
import javafx.scene.input.KeyCode;
import javafx.scene.input.KeyEvent;
import javafx.stage.FileChooser;
import mx.uv.sonimbus.desktop.data.api.ApiErrorKind;
import mx.uv.sonimbus.desktop.data.api.ApiException;
import mx.uv.sonimbus.desktop.data.core.CoreApi;
import mx.uv.sonimbus.desktop.data.core.CoreApi.SharedAttachment;
import mx.uv.sonimbus.desktop.data.core.Message;
import mx.uv.sonimbus.desktop.data.realtime.ChannelConnection;
import mx.uv.sonimbus.desktop.data.realtime.ChannelConnection.ReactionUpdate;
import mx.uv.sonimbus.desktop.data.realtime.RealtimeClient;
import mx.uv.sonimbus.desktop.domain.outbox.OutboxMessage;
import mx.uv.sonimbus.desktop.domain.outbox.OutboxService;
import mx.uv.sonimbus.desktop.domain.outbox.OutboxStatus;
import mx.uv.sonimbus.desktop.domain.session.SessionService;
import mx.uv.sonimbus.desktop.ui.common.BackgroundTasks;
import mx.uv.sonimbus.desktop.ui.common.CoreMessages;
import mx.uv.sonimbus.desktop.ui.common.Dialogs;
import mx.uv.sonimbus.desktop.ui.common.TextFormDialogController;
import mx.uv.sonimbus.desktop.ui.navigation.Navigable;
import mx.uv.sonimbus.desktop.ui.navigation.Parameterized;
import mx.uv.sonimbus.desktop.ui.navigation.ViewManager;

public class TextChannelController implements Navigable, Parameterized<TextChannelParams> {

    static final int PAGE_SIZE = 50;
    static final int CONTENT_MAX = 4000;
    private static final long MAX_ATTACHMENT_BYTES = 25_000_000;
    private static final Pattern GRAPHEME = Pattern.compile("\\X");
    private static final System.Logger LOG = System.getLogger(TextChannelController.class.getName());
    private static final DateTimeFormatter TIME = DateTimeFormatter.ofPattern("d MMM, HH:mm")
            .withZone(ZoneId.systemDefault());

    private final CoreApi core;
    private final RealtimeClient realtime;
    private final BackgroundTasks tasks;
    private final OutboxService outbox;
    private final SessionService sessions;
    private final Map<String, SharedAttachment> attachmentDetails = new HashMap<>();
    private final Set<String> loadingAttachments = new HashSet<>();
    private final Set<String> deletingMessages = new HashSet<>();
    private final Map<ReactionKey, Boolean> pendingReactions = new HashMap<>();
    private ChatTimeline timeline;
    private ViewManager viewManager;
    private TextChannelParams params;
    private ChannelConnection connection;
    private boolean joinedBefore;
    private boolean closed;
    private Path attachmentPath;
    private String attachmentFileId;
    private String attachmentMessageId;
    private boolean sendingAttachment;
    private boolean accessDenied;
    private boolean canModerate;

    private record ReactionKey(String messageId, String emoji) {
    }

    @FXML private Label attachmentLabel;
    @FXML private ImageView attachmentPreview;
    @FXML private Button removeAttachment;
    @FXML private HBox attachmentRow;

    @FXML private ListView<ChatEntry> messagesList;
    @FXML private Label emptyMessagesLabel;

    @FXML private HBox replyBox;
    @FXML private Label replyAuthorLabel;
    @FXML private Label replyPreviewLabel;
    @FXML private Button cancelReplyButton;

    @FXML private Label messageLabel;
    @FXML private TextField messageField;
    @FXML private Button attachButton;
    @FXML private Button sendButton;

    public TextChannelController(CoreApi core, RealtimeClient realtime, BackgroundTasks tasks,
            OutboxService outbox, SessionService sessions) {
        this.core = Objects.requireNonNull(core);
        this.realtime = Objects.requireNonNull(realtime);
        this.tasks = Objects.requireNonNull(tasks);
        this.outbox = Objects.requireNonNull(outbox);
        this.sessions = Objects.requireNonNull(sessions);
    }

    @Override
    public void setViewManager(ViewManager viewManager) {
        this.viewManager = viewManager;
    }

    @FXML
    private void initialize() {
        timeline = new ChatTimeline(messagesList.getItems());
        messagesList.setCellFactory(list -> new MessageCell());
        messagesList.addEventHandler(KeyEvent.KEY_PRESSED, event -> {
            if (event.getCode() == KeyCode.CONTEXT_MENU
                    || (event.getCode() == KeyCode.F10 && event.isShiftDown())) {
                int index = messagesList.getFocusModel().getFocusedIndex();
                messagesList.lookupAll(".list-cell").stream()
                        .filter(MessageCell.class::isInstance)
                        .map(MessageCell.class::cast)
                        .filter(cell -> cell.getIndex() == index && cell.getContextMenu() != null)
                        .findFirst()
                        .ifPresent(cell -> {
                            cell.getContextMenu().show(cell, Side.BOTTOM, 8, 0);
                            event.consume();
                        });
            }
        });
        messagesList.getItems().addListener((ListChangeListener<ChatEntry>) change ->
                showEmptyState());
        messageField.setTextFormatter(new TextFormatter<String>(change ->
                change.getControlNewText().length() <= CONTENT_MAX ? change : null));
        messagesList.sceneProperty().addListener((obs, old, scene) -> {
            if (old != null && scene == null) {
                close();
            }
        });
        removeAttachment.setOnAction(event -> clearAttachment());
        clearAttachment();
    }

    @Override
    public Class<TextChannelParams> parametersType() {
        return TextChannelParams.class;
    }

    @Override
    public void setParameters(TextChannelParams parameters) {
        this.params = Objects.requireNonNull(parameters);
        setSendingAttachment(false);
        setStatus(writable() ? null : "solo lectura");
        loadModerationPermission();
        loadUnsent();
        loadHistory();
        connection = realtime.channel(params.channel().id(), new ConnectionListener());
        connection.connect();
    }

    private void loadModerationPermission() {
        var group = params.group();
        tasks.run(() -> core.listGroupRoles(group.id()), roles -> {
            if (!closed) {
                canModerate = roles.stream().filter(role -> role.role().equals(group.role()))
                        .anyMatch(role -> role.allows("moderate"));
                messagesList.refresh();
            }
        }, error -> {
            if (!closed) {
                LOG.log(System.Logger.Level.DEBUG, "No se pudieron consultar los permisos de moderación", error);
            }
        });
    }

    private boolean writable() {
        return !accessDenied && params != null && params.group().archivedAt() == null;
    }

    private void loadHistory() {
        String channelId = params.channel().id();
        String target = joinedBefore ? null : params.messageId();
        Map<String, Message> beforeRequest = new HashMap<>();
        for (ChatEntry entry : messagesList.getItems()) {
            if (!entry.isPending()) {
                beforeRequest.put(entry.message().id(), entry.message());
            }
        }
        tasks.run(() -> target == null
                ? core.listMessages(channelId, null, PAGE_SIZE)
                : core.messagesAround(channelId, target, PAGE_SIZE), page -> {
            if (closed) {
                return;
            }
            for (Message message : ChatTimeline.oldestFirst(page.data())) {
                Message previous = beforeRequest.get(message.id());
                if (previous == null) {
                    accept(message);
                } else {
                    timeline.updateMessage(message.id(), current ->
                            current == previous && (!current.deleted() || message.deleted()) ? message : current);
                }
            }
            loadAttachmentDetails(page.data());
            scrollToEnd();
            if (target != null) {
                messagesList.getItems().stream()
                        .filter(entry -> entry.message() != null && target.equals(entry.message().id()))
                        .findFirst().ifPresent(entry -> {
                            messagesList.getSelectionModel().select(entry);
                            messagesList.scrollTo(entry);
                        });
            }
            showEmptyState();
        }, error -> {
            if (!closed && !accessDenied) {
                if (target == null && error instanceof ApiException failure
                        && (failure.kind() == ApiErrorKind.NOT_FOUND || failure.kind() == ApiErrorKind.FORBIDDEN
                        || failure.kind() == ApiErrorKind.BANNED)) {
                    loseAccess();
                    return;
                }
                Dialogs.showError(messagesList, CoreMessages.forError(error));
            }
        });
    }

    private void loseAccess() {
        if (closed || accessDenied) {
            return;
        }
        accessDenied = true;
        setSendingAttachment(sendingAttachment);
        messagesList.refresh();
        setStatus("sin acceso");
        params.accessLost().accept(params.channel());
    }

    private void loadUnsent() {
        String channelId = params.channel().id();
        tasks.run(() -> outbox.unsent(channelId), this::showUnsent, error -> { });
    }

    private void showUnsent(List<OutboxMessage> unsent) {
        if (closed) {
            return;
        }
        for (OutboxMessage queued : unsent) {
            if (timeline.hasEntry(queued.clientMessageId())) {
                tasks.run(() -> {
                    outbox.confirm(queued.clientMessageId());
                    return null;
                }, ignored -> { }, error -> { });
                continue;
            }
            ChatEntry entry = queued.status() == OutboxStatus.FAILED
                    ? ChatEntry.failed(queued.clientMessageId(), queued.content())
                    : ChatEntry.pending(queued.clientMessageId(), queued.content());
            timeline.addPending(entry);
            if (entry.isRetryable() && joinedBefore) {
                send(entry);
            }
        }
        scrollToEnd();
    }

    private void accept(Message message) {
        boolean wasPending = timeline.hasUnconfirmed(message.clientMessageId());
        boolean added = timeline.accept(message);
        if (wasPending) {
            tasks.run(() -> {
                outbox.confirm(message.clientMessageId());
                return null;
            }, ignored -> { }, error -> { });
        }
        if (added) {
            scrollToEnd();
        }
    }

    @FXML
    private void onSend() {
        String text = messageField.getText() == null ? "" : messageField.getText().strip();
        if (!writable() || sendingAttachment) {
            return;
        }
        if (attachmentPath != null) {
            sendAttachment(text);
            return;
        }
        if (text.isEmpty()) {
            return;
        }
        String channelId = params.channel().id();
        messageField.clear();
        tasks.run(() -> outbox.enqueue(channelId, text), queued -> {
            if (closed) {
                return;
            }
            ChatEntry entry = ChatEntry.pending(queued.clientMessageId(), queued.content());
            timeline.addPending(entry);
            scrollToEnd();
            send(entry);
        }, error -> {
            if (!closed) {
                messageField.setText(text);
                Dialogs.showError(messagesList, CoreMessages.MESSAGE_NOT_QUEUED);
            }
        });
    }

    private void send(ChatEntry entry) {
        connection.send(entry.clientMessageId(), entry.text()).whenComplete((message, error) ->
                Platform.runLater(() -> {
                    if (closed) {
                        return;
                    }
                    if (error == null) {
                        accept(message);
                        return;
                    }
                    String notice = CoreMessages.forSend(error);
                    if (notice.equals(CoreMessages.MESSAGE_NOT_SENT)) {
                        return;
                    }
                    timeline.markFailed(entry.clientMessageId());
                    tasks.run(() -> {
                        outbox.markFailed(entry.clientMessageId());
                        return null;
                    }, ignored -> { }, failure -> { });
                    Dialogs.showError(messagesList, notice);
                }));
    }

    private void discard(ChatEntry entry) {
        timeline.removePending(entry.clientMessageId());
        tasks.run(() -> {
            outbox.discard(entry.clientMessageId());
            return null;
        }, ignored -> { }, error -> { });
    }

    private boolean isOwn(Message message) {
        return sessions.accountId().filter(id -> id.equals(message.authorId())).isPresent();
    }

    private void editMessage(Message message) {
        var copy = new TextFormDialogController.Copy("Editar mensaje", "Máximo 4000 caracteres.", "Mensaje",
                "", "Guardar cambios");
        viewManager.showMultilineTextForm(copy, Objects.toString(message.content(), ""), CONTENT_MAX,
                (form, input) -> {
                    String content = input.strip();
                    if (content.isEmpty() && message.fileId() == null) {
                        form.showError("Escribe un mensaje antes de guardar.");
                        return;
                    }
                    if (content.equals(Objects.toString(message.content(), ""))) {
                        form.showError("Modifica el mensaje antes de guardar.");
                        return;
                    }
                    form.runSubmission("Guardando…", () -> core.editMessage(message, content),
                            this::applyEdition, this::messageFormError);
                });
    }

    private void deleteMessage(Message message) {
        if (deletingMessages.contains(message.id())) {
            return;
        }
        if (isOwn(message)) {
            if (!Dialogs.confirm(messagesList, "Eliminar mensaje",
                    "El contenido y los adjuntos de este mensaje dejarán de estar disponibles.", "Eliminar")) {
                return;
            }
            deletingMessages.add(message.id());
            tasks.run(() -> {
                core.deleteMessage(message, "");
                return message.id();
            }, id -> applyDeletion(id, "author"), error -> {
                deletingMessages.remove(message.id());
                showMessageError(error);
            });
            return;
        }
        var copy = new TextFormDialogController.Copy("Eliminar por moderación",
                "La eliminación quedará registrada en la actividad de moderación.",
                "Motivo (opcional, hasta 500 caracteres)", "", "Eliminar mensaje");
        viewManager.showMultilineTextForm(copy, "", 500, (form, reason) ->
                form.runSubmission("Eliminando…", () -> {
                    core.deleteMessage(message, reason.strip());
                    return message.id();
                }, id -> applyDeletion(id, "moderation"), this::messageFormError));
    }

    private void chooseReaction(Message message) {
        var copy = new TextFormDialogController.Copy("Reaccionar a un mensaje", "Agrega o retira una reacción.",
                "Emoji", "Escribe o pega un emoji, por ejemplo 👍.", "Reaccionar");
        viewManager.showTextForm(copy, (form, input) -> {
            String emoji = input.strip();
            if (!GRAPHEME.matcher(emoji).matches() || emoji.getBytes(StandardCharsets.UTF_8).length > 32) {
                form.showError("Escribe un solo emoji.");
                return;
            }
            ReactionKey key = new ReactionKey(message.id(), emoji);
            if (pendingReactions.putIfAbsent(key, false) != null) {
                form.showError("Espera a que se actualice la reacción.");
                return;
            }
            form.runSubmission("Actualizando…", () -> core.toggleReaction(message, emoji),
                    state -> finishReaction(key, state), error -> {
                        pendingReactions.remove(key);
                        return messageFormError(error);
                    });
        });
    }

    private void toggleReaction(Message message, String emoji) {
        ReactionKey key = new ReactionKey(message.id(), emoji);
        if (pendingReactions.putIfAbsent(key, false) != null) {
            return;
        }
        tasks.run(() -> core.toggleReaction(message, emoji), state -> finishReaction(key, state), error -> {
            pendingReactions.remove(key);
            showMessageError(error);
        });
    }

    private void finishReaction(ReactionKey key, CoreApi.ReactionState state) {
        if (!Boolean.TRUE.equals(pendingReactions.remove(key)) && !closed) {
            timeline.updateMessage(key.messageId(), message ->
                    message.withReaction(state.emoji(), state.count(), state.active()));
        }
    }

    private void applyEdition(Message updated) {
        if (!closed) {
            timeline.updateMessage(updated.id(), old -> old.withEdition(updated));
        }
    }

    private void applyDeletion(String id, String reason) {
        deletingMessages.remove(id);
        if (!closed) {
            attachmentDetails.remove(id);
            timeline.updateMessage(id, message -> message.withDeletion(reason));
        }
    }

    private void applyReaction(ReactionUpdate reaction) {
        boolean own = sessions.accountId().filter(reaction.userId()::equals).isPresent();
        if (own) {
            pendingReactions.replace(new ReactionKey(reaction.messageId(), reaction.emoji()), true);
        }
        timeline.updateMessage(reaction.messageId(), message ->
                message.withReaction(reaction.emoji(), reaction.count(), own ? reaction.active() : null));
    }

    private Optional<String> messageFormError(Throwable error) {
        return closed ? Optional.empty() : Optional.of(CoreMessages.forError(error));
    }

    private void showMessageError(Throwable error) {
        messageFormError(error).ifPresent(message -> Dialogs.showError(messagesList, message));
    }

    private void onJoined() {
        setStatus(writable() ? null : "solo lectura");
        if (joinedBefore) {
            loadHistory();
        }
        joinedBefore = true;
        if (writable()) {
            for (ChatEntry entry : timeline.pending()) {
                send(entry);
            }
        }
    }

    @FXML
    private void onAttachFile() {
        if (!writable()) {
            return;
        }
        FileChooser chooser = new FileChooser();
        chooser.setTitle("Adjuntar archivo");
        chooser.getExtensionFilters().add(new FileChooser.ExtensionFilter("Archivos permitidos",
                "*.png", "*.jpg", "*.jpeg", "*.webp", "*.pdf", "*.txt", "*.csv",
                "*.docx", "*.xlsx", "*.pptx", "*.odt", "*.ods", "*.odp", "*.zip"));
        File selected = chooser.showOpenDialog(messagesList.getScene().getWindow());
        if (selected == null) {
            return;
        }
        if (selected.length() < 1 || selected.length() > MAX_ATTACHMENT_BYTES) {
            Dialogs.showError(messagesList, "El archivo debe pesar entre 1 byte y 25 MB.");
            return;
        }
        clearAttachment();
        attachmentPath = selected.toPath();
        attachmentMessageId = UUID.randomUUID().toString();
        attachmentLabel.setText(selected.getName() + " · " + selected.length() + " bytes");
        String filename = selected.getName().toLowerCase(Locale.ROOT);
        if (filename.endsWith(".png") || filename.endsWith(".jpg") || filename.endsWith(".jpeg")) {
            attachmentPreview.setImage(new Image(selected.toURI().toString(), 64, 64, true, true, true));
        }
        attachmentRow.setVisible(true);
        attachmentRow.setManaged(true);
    }

    private void sendAttachment(String content) {
        setSendingAttachment(true);
        if (attachmentFileId != null) {
            publishAttachment(content);
            return;
        }
        Path selected = attachmentPath;
        String channelId = params.channel().id();
        tasks.run(() -> core.uploadFile(channelId, selected), fileId -> {
            if (closed) {
                return;
            }
            attachmentFileId = fileId;
            publishAttachment(content);
        }, error -> attachmentFailed("No se pudo subir el archivo. Pulsa Enviar para reintentar."));
    }

    private void publishAttachment(String content) {
        connection.send(attachmentMessageId, content, attachmentFileId).whenComplete((message, error) ->
                Platform.runLater(() -> {
                    if (closed) {
                        return;
                    }
                    if (error != null) {
                        attachmentFailed("No se pudo publicar el adjunto. Pulsa Enviar para reintentar.");
                        return;
                    }
                    accept(message);
                    loadAttachmentDetails(List.of(message));
                    messageField.clear();
                    clearAttachment();
                    setSendingAttachment(false);
                }));
    }

    private void attachmentFailed(String notice) {
        if (!closed) {
            setSendingAttachment(false);
            Dialogs.showError(messagesList, notice);
        }
    }

    private void setSendingAttachment(boolean sending) {
        sendingAttachment = sending;
        sendButton.setDisable(sending || !writable());
        attachButton.setDisable(sending || !writable());
        removeAttachment.setDisable(sending);
        messageField.setDisable(sending || !writable());
    }

    private void clearAttachment() {
        attachmentPath = null;
        attachmentFileId = null;
        attachmentMessageId = null;
        attachmentPreview.setImage(null);
        attachmentRow.setVisible(false);
        attachmentRow.setManaged(false);
    }

    private void downloadAttachment(String fileId) {
        tasks.run(() -> core.downloadFile(fileId), file -> {
            if (closed) {
                return;
            }
            FileChooser chooser = new FileChooser();
            chooser.setTitle("Guardar archivo");
            chooser.setInitialFileName(file.filename());
            File target = chooser.showSaveDialog(messagesList.getScene().getWindow());
            if (target != null) {
                tasks.run(() -> Files.write(target.toPath(), file.contents()), saved -> { },
                        error -> Dialogs.showError(messagesList, "No se pudo guardar el archivo."));
            }
        }, error -> {
            if (!closed) {
                Dialogs.showError(messagesList, CoreMessages.forError(error));
            }
        });
    }

    private void loadAttachmentDetails(List<Message> messages) {
        List<Message> missing = messages.stream()
                .filter(message -> !message.deleted() && message.fileId() != null
                        && !attachmentDetails.containsKey(message.id()) && loadingAttachments.add(message.id()))
                .toList();
        if (missing.isEmpty()) {
            return;
        }
        TextChannelParams channel = params;
        tasks.run(() -> core.describeMessageAttachments(channel.group().id(), channel.channel().id(), missing),
                details -> {
                    missing.forEach(message -> loadingAttachments.remove(message.id()));
                    if (!closed && !details.isEmpty()) {
                        attachmentDetails.putAll(details);
                        messagesList.refresh();
                    }
                }, error -> {
                    missing.forEach(message -> loadingAttachments.remove(message.id()));
                    LOG.log(System.Logger.Level.DEBUG, "No se pudieron consultar los adjuntos del chat", error);
                });
    }

    @FXML
    private void onCancelReply() {
    }

    private void close() {
        closed = true;
        if (connection != null) {
            connection.close();
        }
    }

    private void setStatus(String status) {
        String base = params == null ? "Mensaje para el canal" : "Mensaje para #" + params.channel().name();
        messageLabel.setText(status == null ? base : base + " · " + status);
    }

    private void showEmptyState() {
        boolean empty = messagesList.getItems().isEmpty();
        emptyMessagesLabel.setVisible(empty);
        emptyMessagesLabel.setManaged(empty);
    }

    private void scrollToEnd() {
        if (!messagesList.getItems().isEmpty()) {
            messagesList.scrollTo(messagesList.getItems().size() - 1);
        }
    }

    private final class ConnectionListener implements ChannelConnection.Listener {
        @Override
        public void onJoined() {
            Platform.runLater(() -> {
                if (!closed) {
                    TextChannelController.this.onJoined();
                }
            });
        }

        @Override
        public void onMessage(Message message) {
            Platform.runLater(() -> {
                if (!closed) {
                    accept(message);
                    loadAttachmentDetails(List.of(message));
                }
            });
        }

        @Override
        public void onMessageUpdated(Message message) {
            Platform.runLater(() -> applyEdition(message));
        }

        @Override
        public void onMessageDeleted(String messageId, String reason) {
            Platform.runLater(() -> applyDeletion(messageId, reason));
        }

        @Override
        public void onReactionUpdated(ReactionUpdate reaction) {
            Platform.runLater(() -> {
                if (!closed) {
                    applyReaction(reaction);
                }
            });
        }

        @Override
        public void onDisconnected() {
            Platform.runLater(() -> {
                if (!closed) {
                    setStatus("reconectando…");
                }
            });
        }

        @Override
        public void onAccessDenied() {
            Platform.runLater(TextChannelController.this::loseAccess);
        }
    }

    private final class MessageCell extends ListCell<ChatEntry> {
        private final Label author = new Label();
        private final Label time = new Label();
        private final Label text = new Label();
        private final MessageAttachmentCard attachment;
        private final ContextMenu menu = new ContextMenu();
        private final FlowPane reactions = new FlowPane(6, 6);
        private final VBox box;

        MessageCell() {
            attachment = new MessageAttachmentCard(() -> {
                ChatEntry entry = getItem();
                if (entry != null && entry.message() != null && entry.message().fileId() != null) {
                    downloadAttachment(entry.message().fileId());
                }
            });
            HBox header = new HBox(8, author, time);
            header.setAlignment(javafx.geometry.Pos.CENTER_LEFT);
            box = new VBox(4, header, text, attachment, reactions);
            author.getStyleClass().add("message-author");
            time.getStyleClass().add("message-time");
            text.setWrapText(true);
            text.maxWidthProperty().bind(widthProperty().subtract(48));
        }

        @Override
        protected void updateItem(ChatEntry entry, boolean empty) {
            super.updateItem(entry, empty);
            setText(null);
            menu.hide();
            menu.getItems().clear();
            reactions.getChildren().clear();
            if (empty || entry == null) {
                setGraphic(null);
                setAccessibleText(null);
                setContextMenu(null);
                return;
            }
            text.getStyleClass().removeAll("message-text", "message-pending", "message-deleted");
            if (entry.isPending()) {
                author.setText("Tú");
                boolean failed = entry.state() == SendState.FAILED;
                time.setText(failed ? "No enviado" : "Pendiente · se enviará al reconectar");
                if (failed) {
                    addAction("Descartar mensaje", () -> discard(entry));
                }
                text.getStyleClass().add("message-pending");
            } else {
                Message message = entry.message();
                author.setText(authorName(message));
                time.setText(TIME.format(message.createdInstant())
                        + (message.editedAt() == null || message.deleted() ? "" : " · editado"));
                text.getStyleClass().add(message.deleted() ? "message-deleted" : "message-text");
                if (!message.deleted()) {
                    configureActions(message);
                    showReactions(message);
                }
            }
            setContextMenu(menu.getItems().isEmpty() ? null : menu);
            reactions.setVisible(!reactions.getChildren().isEmpty());
            reactions.setManaged(reactions.isVisible());
            text.setText(entry.isPending() || !entry.message().deleted() ? entry.text()
                    : deletedLabel(entry.message()));
            boolean hasAttachment = !entry.isPending() && !entry.message().deleted()
                    && entry.message().fileId() != null;
            if (hasAttachment) {
                attachment.show(attachmentDetails.get(entry.message().id()));
            }
            boolean hasText = text.getText() != null && !text.getText().isBlank();
            text.setVisible(hasText);
            text.setManaged(hasText);
            attachment.setVisible(hasAttachment);
            attachment.setManaged(hasAttachment);
            setGraphic(box);
            setAccessibleText(author.getText() + ", " + time.getText() + ": " + text.getText());
        }

        private void configureActions(Message message) {
            boolean own = isOwn(message);
            if (writable()) {
                addAction("Reaccionar", () -> {
                    double screenX = menu.getX();
                    double screenY = menu.getY();
                    Platform.runLater(() -> showReactionPicker(message, screenX, screenY));
                });
                if (own) {
                    addAction("Editar mensaje", () -> editMessage(message));
                }
            }
            if (own ? writable() : canModerate && !accessDenied) {
                addAction(own ? "Eliminar mensaje" : "Eliminar por moderación", () -> deleteMessage(message));
            }
        }

        private void showReactionPicker(Message message, double screenX, double screenY) {
            ChatEntry entry = getItem();
            if (!closed && writable() && getScene() != null && entry != null && !entry.isPending()
                    && !entry.message().deleted() && message.id().equals(entry.message().id())) {
                ReactionPicker.show(this, screenX, screenY,
                        emoji -> toggleReaction(message, emoji), () -> chooseReaction(message));
            }
        }

        private void addAction(String label, Runnable run) {
            MenuItem item = new MenuItem(label);
            item.setOnAction(event -> run.run());
            menu.getItems().add(item);
        }

        private void showReactions(Message message) {
            for (Message.Reaction reaction : message.reactions()) {
                Button button = new Button(Integer.toString(reaction.count()));
                Optional<ReactionArtwork> artwork = ReactionArtwork.forEmoji(reaction.emoji());
                artwork.ifPresentOrElse(
                        expression -> button.setGraphic(expression.graphic(24)),
                        () -> button.setText(reaction.emoji() + " " + reaction.count()));
                button.getStyleClass().add("message-reaction");
                if (reaction.reactedByMe()) {
                    button.getStyleClass().add("self-reaction");
                }
                String label = artwork.map(ReactionArtwork::label).orElse(reaction.emoji());
                button.setAccessibleText(label + ", " + reaction.count() + " reacciones"
                        + (reaction.reactedByMe() ? ", incluida la tuya" : ""));
                button.setDisable(!writable());
                button.setOnAction(event -> toggleReaction(message, reaction.emoji()));
                reactions.getChildren().add(button);
            }
        }

        private static String deletedLabel(Message message) {
            return "moderation".equals(message.deletedReason()) ? "Mensaje eliminado por moderación"
                    : "Mensaje eliminado";
        }

        private static String authorName(Message message) {
            String name = message.author() == null ? null : message.author().displayName();
            return name == null || name.isBlank() ? "Usuario" : name;
        }
    }
}
