package mx.uv.sonimbus.desktop;

import java.nio.file.Path;
import java.time.Clock;
import java.util.function.Consumer;
import javafx.application.Platform;
import javafx.stage.Stage;

import mx.uv.sonimbus.desktop.data.api.ApiConfig;
import mx.uv.sonimbus.desktop.data.api.auth.AuthApi;
import mx.uv.sonimbus.desktop.data.api.auth.google.HttpGoogleGateway;
import mx.uv.sonimbus.desktop.data.api.auth.password.HttpPasswordGateway;
import mx.uv.sonimbus.desktop.data.api.auth.registration.HttpRegistrationGateway;
import mx.uv.sonimbus.desktop.data.api.auth.session.HttpAuthenticationGateway;
import mx.uv.sonimbus.desktop.data.browser.google.DesktopGoogleBrowser;
import mx.uv.sonimbus.desktop.data.core.CoreApi;
import mx.uv.sonimbus.desktop.data.core.CoreVoiceTokenGateway;
import mx.uv.sonimbus.desktop.data.local.SqliteOutboxStore;
import mx.uv.sonimbus.desktop.data.logging.AuthLog;
import mx.uv.sonimbus.desktop.data.realtime.RealtimeClient;
import mx.uv.sonimbus.desktop.data.reports.HttpReportGateway;
import mx.uv.sonimbus.desktop.data.session.Session;
import mx.uv.sonimbus.desktop.data.session.WindowsRefreshTokenStore;
import mx.uv.sonimbus.desktop.data.voice.FakeVoiceClient;
import mx.uv.sonimbus.desktop.data.voice.LiveKitVoiceClient;
import mx.uv.sonimbus.desktop.domain.google.GoogleService;
import mx.uv.sonimbus.desktop.domain.outbox.OutboxService;
import mx.uv.sonimbus.desktop.domain.password.PasswordService;
import mx.uv.sonimbus.desktop.domain.registration.RegistrationService;
import mx.uv.sonimbus.desktop.domain.reports.ReportGateway;
import mx.uv.sonimbus.desktop.domain.session.SessionService;
import mx.uv.sonimbus.desktop.domain.voice.VoiceClient;
import mx.uv.sonimbus.desktop.domain.voice.VoiceService;
import mx.uv.sonimbus.desktop.ui.common.BackgroundTasks;
import mx.uv.sonimbus.desktop.ui.voice.VoiceActions;
import mx.uv.sonimbus.desktop.ui.navigation.ControllerFactory;
import mx.uv.sonimbus.desktop.ui.navigation.View;
import mx.uv.sonimbus.desktop.ui.navigation.ViewManager;
import mx.uv.sonimbus.desktop.ui.theme.ThemeManager;

final class AppContext implements AutoCloseable {

    private static final String VOICE_PROPERTY = "sonimbus.voice";

    private final BackgroundTasks backgroundTasks = new BackgroundTasks();
    private final ViewManager viewManager;
    private final SessionService sessions;
    private final GoogleService google;
    private final VoiceActions voiceActions;

    AppContext(Stage stage, ApiConfig config) {
        this(stage, config, false);
    }

    AppContext(Stage stage, ApiConfig config, boolean demo) {
        AuthApi authApi = new AuthApi(config);
        sessions = new SessionService(new HttpAuthenticationGateway(authApi), Clock.systemUTC(),
                WindowsRefreshTokenStore.forServer(
                        Path.of(System.getProperty("user.home"), ".sonimbus"), config.authBaseUrl()));
        google =
                new GoogleService(
                        new HttpGoogleGateway(authApi), new DesktopGoogleBrowser(), sessions);
        ControllerFactory controllers = new ControllerFactory();
        viewManager =
                new ViewManager(
                        stage,
                        controllers,
                        new ThemeManager(),
                        () -> demo || sessions.isAuthenticated());
        Session coreSession = new Session(sessions, () -> Platform.runLater(() -> {
            if (!demo && !sessions.isAuthenticated()) {
                viewManager.show(View.LOGIN);
            }
        }));
        CoreApi coreApi = new CoreApi(config, coreSession);
        VoiceService voice = new VoiceService(new CoreVoiceTokenGateway(coreApi), voiceClient());
        voiceActions = new VoiceActions(voice);
        controllers
                .register(CoreApi.class, coreApi)
                .register(ReportGateway.class, new HttpReportGateway(config, coreSession))
                .register(VoiceService.class, voice)
                .register(VoiceActions.class, voiceActions)
                .register(RealtimeClient.class, new RealtimeClient(config, coreSession))
                .register(
                        OutboxService.class,
                        new OutboxService(
                                new SqliteOutboxStore(
                                        Path.of(System.getProperty("user.home"), ".sonimbus", "outbox.db")),
                                sessions))
                .register(ApiConfig.class, config)
                .register(
                        RegistrationService.class,
                        new RegistrationService(new HttpRegistrationGateway(authApi)))
                .register(
                        PasswordService.class,
                        new PasswordService(new HttpPasswordGateway(authApi), sessions))
                .register(GoogleService.class, google)
                .register(SessionService.class, sessions)
                .register(BackgroundTasks.class, backgroundTasks)
                .register(ViewManager.class, viewManager);
    }

    ViewManager viewManager() {
        return viewManager;
    }

    void restoreSession(Consumer<Boolean> ready) {
        backgroundTasks.run(sessions::restore, ready, failure -> {
            AuthLog.unexpectedFailure("session-restore", failure);
            ready.accept(false);
        });
    }

    @Override
    public void close() {
        voiceActions.close();
        google.close();
        sessions.close();
        backgroundTasks.close();
    }

    private static VoiceClient voiceClient() {
        if ("fake".equalsIgnoreCase(System.getProperty(VOICE_PROPERTY))) {
            return FakeVoiceClient.withDemoParticipants();
        }
        return new LiveKitVoiceClient();
    }
}
