package mx.uv.sonimbus.desktop;

import javafx.application.Application;
import javafx.application.Platform;
import javafx.scene.control.Alert;
import javafx.scene.Scene;
import javafx.scene.control.Label;
import javafx.scene.layout.StackPane;
import javafx.stage.Stage;

import mx.uv.sonimbus.desktop.data.api.ApiConfig;
import mx.uv.sonimbus.desktop.data.instance.SingleInstance;
import mx.uv.sonimbus.desktop.data.logging.AuthLog;
import mx.uv.sonimbus.desktop.ui.navigation.View;
import mx.uv.sonimbus.desktop.ui.navigation.ViewManager;

import java.io.IOException;
import java.nio.file.Path;
import java.util.List;
import java.util.Optional;
import java.util.prefs.Preferences;

public class App extends Application {

    private static final String DEMO_INDEX_KEY = "demoViewIndex";

    private AppContext context;
    private SingleInstance instance;

    @Override
    public void start(Stage stage) {
        try {
            instance =
                    SingleInstance.acquire(
                            Path.of(System.getProperty("user.home"), ".sonimbus"),
                            () ->
                                    Platform.runLater(
                                            () -> {
                                                stage.setIconified(false);
                                                stage.toFront();
                                                stage.requestFocus();
                                            }));
            if (instance == null) {
                Platform.exit();
                return;
            }
        } catch (IOException failure) {
            AuthLog.unexpectedFailure("client-instance", failure);
            new Alert(
                            Alert.AlertType.ERROR,
                            "No se pudo activar Sonimbus. Cierra la instancia anterior e intenta de"
                                + " nuevo.")
                    .showAndWait();
            Platform.exit();
            return;
        }
        List<String> args = getParameters().getRaw();
        Optional<View> demoView = DemoNavigation.requestedView(args, App::nextDemoIndex);
        context = new AppContext(stage, ApiConfig.fromEnvironment(), demoView.isPresent());
        if (demoView.isEmpty() && !args.isEmpty() && !args.get(0).isBlank()) {
            System.err.println(DemoNavigation.usage(args.get(0)));
        }
        if (demoView.isPresent()) {
            show(stage, context.viewManager(), demoView.get(), true);
        } else {
            stage.setTitle("Sonimbus");
            stage.setScene(new Scene(new StackPane(new Label("Comprobando sesión…")), 1280, 800));
            stage.setFullScreen(true);
            stage.show();
            context.restoreSession(restored -> {
                if (stage.isShowing()) {
                    show(stage, context.viewManager(), restored ? View.MAIN : View.LOGIN, false);
                }
            });
        }
    }

    @Override
    public void stop() {
        try {
            if (context != null) {
                context.close();
            }
        } finally {
            if (instance != null) {
                try {
                    instance.close();
                } catch (IOException failure) {
                    AuthLog.unexpectedFailure("client-instance-cleanup", failure);
                }
            }
        }
    }

    public static void main(String[] args) {
        launch(args);
    }

    private static void show(Stage stage, ViewManager viewManager, View view, boolean demo) {
        switch (DemoNavigation.placementOf(view)) {
            case FULL_WINDOW -> viewManager.show(view);
            case CONTENT -> {
                viewManager.show(View.MAIN);
                viewManager.showContent(view);
            }
            case DIALOG -> viewManager.show(View.MAIN);
        }
        stage.setTitle(demo ? DemoNavigation.windowTitle(view) : "Sonimbus");
        stage.show();
        if (DemoNavigation.placementOf(view) == DemoNavigation.Placement.DIALOG) {
            Platform.runLater(() -> viewManager.showDialog(view, DemoNavigation.dialogTitle(view)));
        }
    }

    private static int nextDemoIndex() {
        Preferences prefs = Preferences.userNodeForPackage(App.class);
        int index = Math.floorMod(prefs.getInt(DEMO_INDEX_KEY, 0), View.values().length);
        prefs.putInt(DEMO_INDEX_KEY, index + 1);
        return index;
    }
}
