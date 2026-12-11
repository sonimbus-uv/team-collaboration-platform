package mx.uv.sonimbus.desktop.ui.navigation;

import javafx.fxml.FXMLLoader;
import javafx.scene.Parent;
import javafx.scene.Scene;
import javafx.stage.Modality;
import javafx.stage.Stage;
import javafx.util.Callback;

import mx.uv.sonimbus.desktop.ui.common.TextFormDialogController;
import mx.uv.sonimbus.desktop.ui.theme.ThemeManager;

import java.io.IOException;
import java.io.UncheckedIOException;
import java.net.URL;
import java.time.LocalDate;
import java.util.Objects;
import java.util.function.BiConsumer;
import java.util.function.BooleanSupplier;
import java.util.function.Consumer;
import java.util.function.Supplier;

public final class ViewManager {

    static final String UI_ROOT = "/mx/uv/sonimbus/desktop/ui/";
    private static final String THEME = "/mx/uv/sonimbus/desktop/css/theme.css";

    private final Stage stage;
    private final Callback<Class<?>, Object> controllerFactory;
    private final ThemeManager themeManager;
    private final BooleanSupplier authenticated;
    private ContentHost contentHost;

    public ViewManager(Stage stage, Callback<Class<?>, Object> controllerFactory) {
        this(stage, controllerFactory, new ThemeManager());
    }

    public ViewManager(
            Stage stage, Callback<Class<?>, Object> controllerFactory, ThemeManager themeManager) {
        this(stage, controllerFactory, themeManager, () -> true);
    }

    public ViewManager(
            Stage stage,
            Callback<Class<?>, Object> controllerFactory,
            ThemeManager themeManager,
            BooleanSupplier authenticated) {
        this.stage = Objects.requireNonNull(stage);
        this.controllerFactory = Objects.requireNonNull(controllerFactory);
        this.themeManager = Objects.requireNonNull(themeManager);
        this.authenticated = Objects.requireNonNull(authenticated);
    }

    public void bringToFront() {
        stage.setIconified(false);
        stage.toFront();
        stage.requestFocus();
    }

    public void show(View view) {
        show(view, null);
    }

    public void show(View view, Object parameters) {
        if (!hasAccess(view)) {
            view = View.LOGIN;
            parameters = null;
        }
        FXMLLoader loader = load(view, parameters);
        Parent root = loader.getRoot();
        contentHost = loader.getController() instanceof ContentHost host ? host : null;

        if (stage.getScene() == null) {
            Scene scene = new Scene(root, 1280, 800);
            scene.getStylesheets().add(resource(THEME).toExternalForm());
            stage.setScene(scene);
        } else {
            stage.getScene().setRoot(root);
        }
    }

    public void showContent(View view) {
        showContent(view, null);
    }

    public void showContent(View view, Object parameters) {
        if (!hasAccess(view)) {
            show(View.LOGIN);
            return;
        }
        ContentHost host = requireContentHost();
        host.setContent(view, load(view, parameters).getRoot());
    }

    public void closeContent() {
        requireContentHost().clearContent();
    }

    public void showDialog(View view, String title) {
        showDialog(view, title, null);
    }

    public void showDialog(View view, String title, Object parameters) {
        if (!hasAccess(view)) {
            show(View.LOGIN);
            return;
        }
        showModal(load(view, parameters).getRoot(), title);
    }

    public void showTextForm(TextFormDialogController.Copy copy,
            BiConsumer<TextFormDialogController, String> onSubmit) {
        openTextForm(copy, form -> form.configure(copy, input -> onSubmit.accept(form, input)));
    }

    public void showTextForm(TextFormDialogController.Copy copy, String initial,
            BiConsumer<TextFormDialogController, String> onSubmit) {
        openTextForm(copy, form -> {
            form.configure(copy, input -> onSubmit.accept(form, input));
            form.setInitialInput(new TextFormDialogController.Input(initial, ""));
        });
    }

    public void showTextFormWithDescription(TextFormDialogController.Copy copy,
            TextFormDialogController.FieldLimits limits, TextFormDialogController.Input initial,
            BiConsumer<TextFormDialogController, TextFormDialogController.Input> onSubmit) {
        openTextForm(copy, form -> {
            form.configureWithDescription(copy, limits.text(), limits.description(),
                    input -> onSubmit.accept(form, input));
            form.setInitialInput(initial);
        });
    }

    public void showMultilineTextForm(TextFormDialogController.Copy copy, String initial, int maxLength,
            BiConsumer<TextFormDialogController, String> onSubmit) {
        openTextForm(copy, form -> form.configureMultiline(copy, initial, maxLength,
                input -> onSubmit.accept(form, input)));
    }

    public void showTextConfirmation(TextFormDialogController.Copy copy, Consumer<TextFormDialogController> onConfirm) {
        openTextForm(copy, form -> form.configureConfirmation(copy, () -> onConfirm.accept(form)));
    }

    public void showDatedTextForm(TextFormDialogController.DatedForm spec, Supplier<LocalDate> earliestDate,
            BiConsumer<TextFormDialogController, TextFormDialogController.DatedInput> onSubmit) {
        openTextForm(spec.copy(), form -> form.configureDated(spec, earliestDate, input -> onSubmit.accept(form, input)));
    }

    private void openTextForm(TextFormDialogController.Copy copy, Consumer<TextFormDialogController> configure) {
        if (!authenticated.getAsBoolean()) {
            show(View.LOGIN);
            return;
        }
        FXMLLoader loader = loadFxml("common/text-form-dialog.fxml");
        TextFormDialogController form = loader.getController();
        configure.accept(form);
        showModal(loader.getRoot(), copy.title());
    }

    private void showModal(Parent root, String title) {
        Scene scene = new Scene(root);
        scene.getStylesheets().add(resource(THEME).toExternalForm());
        Stage dialog = new Stage();
        dialog.initOwner(stage);
        dialog.initModality(Modality.WINDOW_MODAL);
        dialog.setTitle(title);
        dialog.setResizable(false);
        dialog.setScene(scene);
        dialog.showAndWait();
    }

    private ContentHost requireContentHost() {

        if (contentHost == null) {
            throw new IllegalStateException("La vista actual no tiene área de contenido");
        }

        return contentHost;
    }

    private boolean hasAccess(View view) {
        return !view.requiresSession() || authenticated.getAsBoolean();
    }

    private FXMLLoader load(View view, Object parameters) {
        FXMLLoader loader = loadFxml(view.fxml());
        Object controller = loader.getController();

        if (controller instanceof Navigable navigable) {
            navigable.setViewManager(this);
        }

        deliverParameters(view, controller, parameters);

        return loader;
    }

    private FXMLLoader loadFxml(String path) {
        FXMLLoader loader = new FXMLLoader(resource(UI_ROOT + path));
        loader.setControllerFactory(controllerFactory);
        try {
            loader.load();
        } catch (IOException e) {
            throw new UncheckedIOException("No se pudo cargar la vista " + path, e);
        }
        themeManager.register(loader.getRoot());
        return loader;
    }

    static void deliverParameters(View view, Object controller, Object parameters) {

        if (parameters == null) {
            return;
        }

        if (!(controller instanceof Parameterized<?> target)) {
            throw new IllegalArgumentException("La vista " + view + " no recibe parámetros");
        }

        deliver(view, target, parameters);
    }

    private static <P> void deliver(View view, Parameterized<P> target, Object parameters) {

        Class<P> type = target.parametersType();

        if (!type.isInstance(parameters)) {
            throw new IllegalArgumentException(
                    "La vista "
                            + view
                            + " espera "
                            + type.getSimpleName()
                            + ", no "
                            + parameters.getClass().getSimpleName());
        }

        target.setParameters(type.cast(parameters));
    }

    private static URL resource(String path) {
        return Objects.requireNonNull(
                ViewManager.class.getResource(path), () -> "Recurso no encontrado: " + path);
    }
}
