package mx.uv.sonimbus.desktop.data.core;

import java.time.Instant;
import java.util.ArrayList;
import java.util.List;

public record Message(
        String id,
        String channelId,
        String authorId,
        Author author,
        String clientMessageId,
        String content,
        String replyTo,
        String fileId,
        String createdAt,
        String editedAt,
        boolean deleted,
        String deletedReason,
        List<Reaction> reactions) {

    public Message {
        reactions = reactions == null ? List.of() : List.copyOf(reactions);
    }

    public Message(String id, String channelId, String authorId, Author author, String clientMessageId,
            String content, String replyTo, String fileId, String createdAt, String editedAt, boolean deleted) {
        this(id, channelId, authorId, author, clientMessageId, content, replyTo, fileId, createdAt, editedAt,
                deleted, null, List.of());
    }

    public record Author(String id, String displayName) {
    }

    public record Reaction(String emoji, int count, boolean reactedByMe) {
    }

    public Message withEdition(Message edition) {
        if (deleted || edition.editedAt() == null
                || (editedAt != null && !Instant.parse(edition.editedAt()).isAfter(Instant.parse(editedAt)))) {
            return this;
        }
        return new Message(id, channelId, authorId, edition.author() == null ? author : edition.author(),
                clientMessageId, edition.content(), replyTo, fileId, createdAt, edition.editedAt(), false, null,
                reactions);
    }

    public Message withDeletion(String reason) {
        return new Message(id, channelId, authorId, author, clientMessageId, null, replyTo, null, createdAt,
                editedAt, true, reason, List.of());
    }

    public Message withReaction(String emoji, int count, Boolean ownActive) {
        if (deleted) {
            return this;
        }
        List<Reaction> updated = new ArrayList<>(reactions);
        for (int index = 0; index < updated.size(); index++) {
            Reaction reaction = updated.get(index);
            if (reaction.emoji().equals(emoji)) {
                if (count == 0) {
                    updated.remove(index);
                } else {
                    updated.set(index, new Reaction(emoji, count,
                            ownActive == null ? reaction.reactedByMe() : ownActive));
                }
                return withReactions(updated);
            }
        }
        if (count == 0) {
            return this;
        }
        updated.add(new Reaction(emoji, count, Boolean.TRUE.equals(ownActive)));
        return withReactions(updated);
    }

    private Message withReactions(List<Reaction> updated) {
        return new Message(id, channelId, authorId, author, clientMessageId, content, replyTo, fileId, createdAt,
                editedAt, deleted, deletedReason, updated);
    }

    public Instant createdInstant() {
        return Instant.parse(createdAt);
    }
}
