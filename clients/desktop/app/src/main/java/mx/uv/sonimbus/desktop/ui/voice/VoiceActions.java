package mx.uv.sonimbus.desktop.ui.voice;

import java.util.Objects;
import java.util.concurrent.Executor;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.function.Consumer;
import javafx.application.Platform;
import mx.uv.sonimbus.desktop.data.logging.AuthLog;
import mx.uv.sonimbus.desktop.domain.voice.VoiceService;
import mx.uv.sonimbus.desktop.ui.common.BackgroundTasks;

public final class VoiceActions implements AutoCloseable {
    private final VoiceService voice;
    private final Executor worker;
    private final BackgroundTasks tasks;
    private boolean closed;

    public VoiceActions(VoiceService voice) {
        this(voice, Executors.newSingleThreadExecutor(action -> {
            Thread thread = new Thread(action, "sonimbus-voice");
            thread.setDaemon(true);
            return thread;
        }), Platform::runLater);
    }

    public VoiceActions(VoiceService voice, Executor worker, Executor ui) {
        this.voice = Objects.requireNonNull(voice);
        this.worker = Objects.requireNonNull(worker);
        this.tasks = new BackgroundTasks(worker, ui);
    }

    public void join(String channelId, Runnable completed, Consumer<Throwable> failed) {
        run(() -> {
            voice.join(channelId);
            return null;
        }, completed, failed);
    }

    public void mute(boolean muted, Runnable completed, Consumer<Throwable> failed) {
        run(() -> {
            voice.setMicrophoneMuted(muted);
            return null;
        }, completed, failed);
    }

    public void camera(boolean enabled, Runnable completed, Consumer<Throwable> failed) {
        run(() -> {
            voice.setCameraEnabled(enabled);
            return null;
        }, completed, failed);
    }

    public void leave() {
        if (!closed) {
            worker.execute(this::disconnect);
        }
    }

    private void disconnect() {
        try {
            voice.leave();
        } catch (RuntimeException | LinkageError failure) {
            AuthLog.unexpectedFailure("voice-disconnect", failure);
        }
    }

    private void run(BackgroundTasks.Work<Void> command, Runnable completed, Consumer<Throwable> failed) {
        tasks.run(command, ignored -> completed.run(), failed);
    }

    @Override
    public void close() {
        if (closed) {
            return;
        }
        leave();
        closed = true;
        if (worker instanceof ExecutorService service) {
            service.shutdown();
        }
    }
}
