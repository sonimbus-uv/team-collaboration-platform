package mx.uv.sonimbus.desktop.ui.chat;

import java.time.Instant;
import java.util.ArrayList;
import java.util.Collection;
import java.util.Collections;
import java.util.List;
import java.util.Objects;
import java.util.function.UnaryOperator;
import mx.uv.sonimbus.desktop.data.core.Message;

final class ChatTimeline {

    private final List<ChatEntry> entries;

    ChatTimeline(List<ChatEntry> entries) {
        this.entries = Objects.requireNonNull(entries);
    }

    boolean accept(Message message) {
        for (int i = 0; i < entries.size(); i++) {
            ChatEntry entry = entries.get(i);
            if (!entry.isPending() && entry.message().id().equals(message.id())) {
                return false;
            }
            if (entry.isPending() && entry.clientMessageId().equals(message.clientMessageId())) {
                entries.remove(i);
                break;
            }
        }
        entries.add(insertionIndex(message.createdInstant()), ChatEntry.confirmed(message));
        return true;
    }

    void acceptAll(Collection<Message> messages) {
        for (Message message : messages) {
            accept(message);
        }
    }

    void updateMessage(String messageId, UnaryOperator<Message> update) {
        for (int index = 0; index < entries.size(); index++) {
            ChatEntry entry = entries.get(index);
            if (!entry.isPending() && messageId.equals(entry.message().id())) {
                Message updated = update.apply(entry.message());
                if (!updated.equals(entry.message())) {
                    entries.set(index, ChatEntry.confirmed(updated));
                }
                return;
            }
        }
    }

    void addPending(ChatEntry entry) {
        entries.add(entry);
    }

    void markFailed(String clientMessageId) {
        for (int i = 0; i < entries.size(); i++) {
            ChatEntry entry = entries.get(i);
            if (entry.isPending() && entry.clientMessageId().equals(clientMessageId)) {
                entries.set(i, entry.asFailed());
                return;
            }
        }
    }

    boolean hasEntry(String clientMessageId) {
        return entries.stream().anyMatch(entry -> entry.clientMessageId().equals(clientMessageId));
    }

    boolean hasUnconfirmed(String clientMessageId) {
        return entries.stream().anyMatch(entry -> entry.isPending() && entry.clientMessageId().equals(clientMessageId));
    }

    void removePending(String clientMessageId) {
        entries.removeIf(entry -> entry.isPending() && entry.clientMessageId().equals(clientMessageId));
    }

    List<ChatEntry> pending() {
        return entries.stream().filter(ChatEntry::isRetryable).toList();
    }

    private int insertionIndex(Instant createdAt) {
        int index = 0;
        for (int i = 0; i < entries.size(); i++) {
            ChatEntry entry = entries.get(i);
            if (entry.isPending()) {
                break;
            }
            if (!entry.message().createdInstant().isAfter(createdAt)) {
                index = i + 1;
            }
        }
        return index;
    }

    static List<Message> oldestFirst(List<Message> newestFirst) {
        List<Message> copy = new ArrayList<>(newestFirst);
        Collections.reverse(copy);
        return copy;
    }
}
