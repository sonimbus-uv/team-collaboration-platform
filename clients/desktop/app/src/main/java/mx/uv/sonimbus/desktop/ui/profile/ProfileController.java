package mx.uv.sonimbus.desktop.ui.profile;

import javafx.beans.binding.Bindings;
import javafx.fxml.FXML;
import javafx.scene.control.Button;
import javafx.scene.control.Label;
import javafx.scene.control.PasswordField;
import javafx.scene.control.ScrollPane;
import javafx.scene.control.TextField;
import javafx.scene.control.TitledPane;
import javafx.scene.control.ToggleButton;
import javafx.scene.layout.FlowPane;
import javafx.scene.layout.GridPane;
import javafx.scene.layout.HBox;
import javafx.scene.layout.StackPane;
import javafx.scene.layout.VBox;

import mx.uv.sonimbus.desktop.data.core.CoreApi;
import mx.uv.sonimbus.desktop.data.core.Profile;
import mx.uv.sonimbus.desktop.data.logging.AuthLog;
import mx.uv.sonimbus.desktop.domain.password.ChangePasswordRequest;
import mx.uv.sonimbus.desktop.domain.password.PasswordError;
import mx.uv.sonimbus.desktop.domain.password.PasswordException;
import mx.uv.sonimbus.desktop.domain.password.PasswordService;
import mx.uv.sonimbus.desktop.domain.session.AuthenticationException;
import mx.uv.sonimbus.desktop.domain.session.SessionService;
import mx.uv.sonimbus.desktop.ui.auth.common.AuthMessages;
import mx.uv.sonimbus.desktop.ui.auth.common.PasswordMessages;
import mx.uv.sonimbus.desktop.ui.auth.login.LoginNotice;
import mx.uv.sonimbus.desktop.ui.common.AlertBox;
import mx.uv.sonimbus.desktop.ui.common.BackgroundTasks;
import mx.uv.sonimbus.desktop.ui.common.BusyButton;
import mx.uv.sonimbus.desktop.ui.common.CoreMessages;
import mx.uv.sonimbus.desktop.ui.common.Initials;
import mx.uv.sonimbus.desktop.ui.common.PasswordVisibility;
import mx.uv.sonimbus.desktop.ui.navigation.Parameterized;
import mx.uv.sonimbus.desktop.ui.navigation.View;
import mx.uv.sonimbus.desktop.ui.navigation.ViewManager;

import java.util.Objects;

public class ProfileController implements Parameterized<ProfileParams> {

    private static final int DISPLAY_NAME_MAX = 100;
    private static final double TWO_COLUMN_WIDTH = 780;

    private final CoreApi core;
    private final SessionService sessions;
    private final PasswordService passwords;
    private boolean changingPassword;
    private final BackgroundTasks backgroundTasks;
    private final ViewManager viewManager;
    private boolean loggingOut;
    private boolean active = true;
    private boolean savingProfile;
    private String displayName = "";
    private ProfileParams params = new ProfileParams(profile -> { });

    @FXML private ScrollPane profileScroll;
    @FXML private GridPane profileSections;
    @FXML private VBox profileDetails;
    @FXML private VBox profilePreferences;
    @FXML private javafx.scene.Node googleLink;
    @FXML private GoogleLinkController googleLinkController;

    @FXML private HBox profileSavedBox;
    @FXML private Label profileSavedLabel;
    @FXML private HBox profileErrorBox;
    @FXML private Label profileErrorLabel;
    @FXML private Label avatarInitialsLabel;
    @FXML private Label displayNameLabel;
    @FXML private Label emailLabel;
    @FXML private TextField nameField;
    @FXML private Button editProfileButton;
    @FXML private FlowPane profileEditActions;
    @FXML private Button saveProfileButton;
    @FXML private Button discardProfileButton;

    @FXML private HBox passwordSavedBox;
    @FXML private Label passwordSavedLabel;
    @FXML private HBox passwordErrorBox;
    @FXML private Label passwordErrorLabel;
    @FXML private PasswordField currentPasswordField;
    @FXML private TextField currentPasswordVisibleField;
    @FXML private ToggleButton showCurrentPasswordToggle;
    @FXML private PasswordField newPasswordField;
    @FXML private TextField newPasswordVisibleField;
    @FXML private ToggleButton showNewPasswordToggle;
    @FXML private PasswordField confirmPasswordField;
    @FXML private TextField confirmPasswordVisibleField;
    @FXML private ToggleButton showConfirmPasswordToggle;
    @FXML private HBox confirmPasswordErrorBox;
    @FXML private Label confirmPasswordErrorLabel;
    @FXML private Button updatePasswordButton;
    @FXML private TitledPane accountSessionPane;
    @FXML private ToggleButton passwordFormToggle;
    @FXML private VBox passwordForm;

    @FXML private Button logoutButton;
    @FXML private StackPane logoutConfirmOverlay;
    @FXML private Button cancelLogoutButton;
    @FXML private Button confirmLogoutButton;
    @FXML private HBox logoutErrorBox;
    @FXML private Label logoutErrorIconLabel;
    @FXML private Label logoutErrorLabel;

    public ProfileController(
            CoreApi core,
            SessionService sessions,
            PasswordService passwords,
            BackgroundTasks backgroundTasks,
            ViewManager viewManager) {
        this.core = Objects.requireNonNull(core);
        this.sessions = Objects.requireNonNull(sessions);
        this.passwords = Objects.requireNonNull(passwords);
        this.backgroundTasks = Objects.requireNonNull(backgroundTasks);
        this.viewManager = Objects.requireNonNull(viewManager);
    }

    @Override
    public Class<ProfileParams> parametersType() {
        return ProfileParams.class;
    }

    @Override
    public void setParameters(ProfileParams parameters) {
        params = Objects.requireNonNull(parameters);
    }

    @FXML
    private void initialize() {
        PasswordVisibility.bind(currentPasswordField, currentPasswordVisibleField);
        PasswordVisibility.bind(newPasswordField, newPasswordVisibleField);
        PasswordVisibility.bind(confirmPasswordField, confirmPasswordVisibleField);
        sessions.email().ifPresentOrElse(
                emailLabel::setText,
                () -> {
                    var linkedEmail = googleLinkController.linkedEmailProperty();
                    emailLabel.textProperty().bind(
                            Bindings.when(linkedEmail.isEmpty())
                                    .then("Correo no disponible")
                                    .otherwise(linkedEmail));
                });
        showDisplayName("");
        editProfileButton.setDisable(true);
        if (sessions.isAuthenticated()) {
            backgroundTasks.run(core::myProfile, profile -> {
                if (active) {
                    profile.ifPresent(value -> showDisplayName(value.displayName()));
                    editProfileButton.setDisable(false);
                }
            }, failure -> {
                if (active) {
                    showProfileError(CoreMessages.forError(failure));
                    editProfileButton.setDisable(!sessions.isAuthenticated());
                }
            });
        }
        profileScroll.viewportBoundsProperty().addListener((obs, before, after) -> {
            if ((before.getWidth() < TWO_COLUMN_WIDTH) != (after.getWidth() < TWO_COLUMN_WIDTH)) {
                layoutSections(after.getWidth() < TWO_COLUMN_WIDTH);
            }
        });
        layoutSections(profileScroll.getViewportBounds().getWidth() < TWO_COLUMN_WIDTH);
        nameField.textProperty().addListener((obs, previous, current) -> {
            nameField.getStyleClass().remove("field-invalid");
            AlertBox.hide(profileErrorBox);
        });
        nameField.focusedProperty().addListener((obs, previous, focused) -> {
            if (focused) {
                saveProfileButton.setDefaultButton(true);
                updatePasswordButton.setDefaultButton(false);
            }
        });
        accountSessionPane.expandedProperty().addListener((obs, previous, expanded) -> {
            if (!expanded) {
                passwordFormToggle.setSelected(false);
                onTogglePasswordForm();
            }
        });
        logoutButton.setDisable(!sessions.isAuthenticated());
        profileScroll
                .sceneProperty()
                .addListener(
                        (observable, previous, current) -> {
                            if (previous != null && current == null) {
                                active = false;
                                clearPasswordFields();
                            }
                        });
        for (TextField field :
                new TextField[] {
                    currentPasswordField, currentPasswordVisibleField,
                    newPasswordField, newPasswordVisibleField,
                    confirmPasswordField, confirmPasswordVisibleField
                }) {
            field.textProperty()
                    .addListener(
                            (observable, previous, current) -> {
                                field.getStyleClass().remove("field-invalid");
                                AlertBox.hide(passwordErrorBox);
                                AlertBox.hide(confirmPasswordErrorBox);
                                AlertBox.hide(passwordSavedBox);
                            });
            field.focusedProperty()
                    .addListener(
                            (observable, previous, focused) -> {
                                if (focused) {
                                    saveProfileButton.setDefaultButton(false);
                                    updatePasswordButton.setDefaultButton(true);
                                }
                            });
        }
        googleLinkController
                .busyProperty()
                .addListener(
                        (observable, previous, busy) -> {
                            logoutButton.setDisable(
                                    busy
                                            || changingPassword
                                            || loggingOut
                                            || !sessions.isAuthenticated());
                            updatePasswordButton.setDisable(
                                    busy
                                            || changingPassword
                                            || loggingOut
                                            || !sessions.isAuthenticated());
                        });
        logoutButton.setDisable(googleLinkController.isBusy() || !sessions.isAuthenticated());
        updatePasswordButton.setDisable(
                googleLinkController.isBusy() || !sessions.isAuthenticated());
    }

    private void layoutSections(boolean stacked) {
        GridPane.setColumnSpan(profileDetails, stacked ? 2 : 1);
        GridPane.setColumnSpan(profilePreferences, stacked ? 2 : 1);
        GridPane.setColumnIndex(profilePreferences, stacked ? 0 : 1);
        GridPane.setRowIndex(profilePreferences, stacked ? 1 : 0);
    }

    private void showDisplayName(String name) {
        displayName = Objects.requireNonNullElse(name, "");
        displayNameLabel.setText(displayName.isBlank() ? "Sin nombre visible" : displayName);
        avatarInitialsLabel.setText(Initials.of(displayName));
    }

    @FXML
    private void onBack() {
        viewManager.closeContent();
    }

    @FXML
    private void onEditProfile() {
        nameField.setText(displayName);
        AlertBox.hide(profileSavedBox);
        setEditingProfile(true);
        nameField.requestFocus();
    }

    @FXML
    private void onSaveProfile() {
        if (!nameField.isVisible() || savingProfile || !sessions.isAuthenticated()) {
            return;
        }
        String name = nameField.getText().strip();
        if (name.isEmpty() || name.codePointCount(0, name.length()) > DISPLAY_NAME_MAX) {
            if (!nameField.getStyleClass().contains("field-invalid")) {
                nameField.getStyleClass().add("field-invalid");
            }
            showProfileError("El nombre visible debe tener entre 1 y 100 caracteres.");
            nameField.requestFocus();
            return;
        }
        if (name.equals(displayName)) {
            setEditingProfile(false);
            editProfileButton.requestFocus();
            return;
        }
        setSavingProfile(true);
        backgroundTasks.run(() -> core.saveDisplayName(name), this::onProfileSaved, failure -> {
            if (active) {
                setSavingProfile(false);
                showProfileError(CoreMessages.forError(failure));
            }
        });
    }

    @FXML
    private void onDiscardProfile() {
        if (!savingProfile) {
            nameField.setText(displayName);
            AlertBox.hide(profileErrorBox);
            setEditingProfile(false);
            editProfileButton.requestFocus();
        }
    }

    private void onProfileSaved(Profile profile) {
        params.onProfileUpdated().accept(profile);
        if (active) {
            setSavingProfile(false);
            showDisplayName(profile.displayName());
            setEditingProfile(false);
            AlertBox.setShown(profileSavedBox, true);
            editProfileButton.requestFocus();
        }
    }

    private void showProfileError(String message) {
        profileErrorLabel.setText(message);
        AlertBox.setShown(profileErrorBox, true);
    }

    private void setEditingProfile(boolean editing) {
        AlertBox.setShown(nameField, editing);
        AlertBox.setShown(displayNameLabel, !editing);
        AlertBox.setShown(editProfileButton, !editing);
        AlertBox.setShown(profileEditActions, editing);
        saveProfileButton.setDefaultButton(editing);
    }

    private void setSavingProfile(boolean busy) {
        savingProfile = busy;
        nameField.setEditable(!busy);
        discardProfileButton.setDisable(busy);
        BusyButton.setBusy(saveProfileButton, busy, "Guardando…");
    }

    @FXML
    private void onTogglePasswordForm() {
        boolean visible = passwordFormToggle.isSelected();
        AlertBox.setShown(passwordForm, visible);
        if (visible) {
            currentPasswordField.requestFocus();
        } else {
            updatePasswordButton.setDefaultButton(false);
            clearPasswordFields();
        }
    }

    @FXML
    private void onToggleCurrentPasswordVisibility() {
        PasswordVisibility.apply(
                showCurrentPasswordToggle, currentPasswordField, currentPasswordVisibleField);
        showCurrentPasswordToggle.setAccessibleText(
                showCurrentPasswordToggle.isSelected()
                        ? "Ocultar contraseña actual"
                        : "Mostrar contraseña actual");
    }

    @FXML
    private void onToggleNewPasswordVisibility() {
        PasswordVisibility.apply(showNewPasswordToggle, newPasswordField, newPasswordVisibleField);
        showNewPasswordToggle.setAccessibleText(
                showNewPasswordToggle.isSelected()
                        ? "Ocultar nueva contraseña"
                        : "Mostrar nueva contraseña");
    }

    @FXML
    private void onToggleConfirmPasswordVisibility() {
        PasswordVisibility.apply(
                showConfirmPasswordToggle, confirmPasswordField, confirmPasswordVisibleField);
        showConfirmPasswordToggle.setAccessibleText(
                showConfirmPasswordToggle.isSelected()
                        ? "Ocultar confirmación de contraseña"
                        : "Mostrar confirmación de contraseña");
    }

    @FXML
    private void onUpdatePassword() {
        if (changingPassword || loggingOut || googleLinkController.isBusy() || !active) {
            return;
        }
        ChangePasswordRequest request =
                new ChangePasswordRequest(
                        currentPasswordField.getText(),
                        newPasswordField.getText(),
                        confirmPasswordField.getText());
        setChangingPassword(true);
        backgroundTasks.run(
                () -> {
                    passwords.changePassword(request);
                    return null;
                },
                ignored -> viewManager.show(View.LOGIN, LoginNotice.PASSWORD_UPDATED),
                this::onPasswordChangeFailed);
    }

    private void onPasswordChangeFailed(Throwable failure) {
        if (failure instanceof PasswordException passwordFailure && !sessions.isAuthenticated()) {
            LoginNotice notice =
                    passwordFailure.kind() == PasswordError.UNCERTAIN
                            ? LoginNotice.PASSWORD_UNCERTAIN
                            : LoginNotice.SESSION_EXPIRED;
            viewManager.show(View.LOGIN, notice);
            return;
        }
        if (!active) {
            return;
        }
        setChangingPassword(false);
        String message = AuthMessages.UNEXPECTED;
        if (failure instanceof PasswordException passwordFailure) {
            message = PasswordMessages.failure(passwordFailure);
            String confirmation = AuthMessages.forConfirmation(passwordFailure.problems());
            if (confirmation != null) {
                confirmPasswordErrorLabel.setText(confirmation);
                AlertBox.setShown(confirmPasswordErrorBox, true);
            }
            if (passwordFailure.kind() == PasswordError.INVALID_CURRENT) {
                markInvalidCurrentPassword();
            }
        } else {
            AuthLog.unexpectedFailure("change-password", failure);
        }
        passwordErrorLabel.setText(message);
        AlertBox.setShown(passwordErrorBox, true);
    }

    private void markInvalidCurrentPassword() {
        for (TextField field :
                new TextField[] {currentPasswordField, currentPasswordVisibleField}) {
            if (!field.getStyleClass().contains("field-invalid")) {
                field.getStyleClass().add("field-invalid");
            }
        }
        (showCurrentPasswordToggle.isSelected()
                        ? currentPasswordVisibleField
                        : currentPasswordField)
                .requestFocus();
    }

    private void setChangingPassword(boolean busy) {
        changingPassword = busy;
        googleLink.setDisable(busy);
        AlertBox.hide(passwordErrorBox);
        AlertBox.hide(confirmPasswordErrorBox);
        AlertBox.hide(passwordSavedBox);
        BusyButton.setBusy(updatePasswordButton, busy, "Actualizando…");
        currentPasswordField.setEditable(!busy);
        newPasswordField.setEditable(!busy);
        confirmPasswordField.setEditable(!busy);
        currentPasswordVisibleField.setEditable(!busy);
        newPasswordVisibleField.setEditable(!busy);
        confirmPasswordVisibleField.setEditable(!busy);
        showCurrentPasswordToggle.setDisable(busy);
        showNewPasswordToggle.setDisable(busy);
        showConfirmPasswordToggle.setDisable(busy);
        logoutButton.setDisable(busy);
        saveProfileButton.setDisable(busy);
        discardProfileButton.setDisable(busy);
    }

    private void clearPasswordFields() {
        currentPasswordField.clear();
        newPasswordField.clear();
        confirmPasswordField.clear();
    }

    @FXML
    private void onLogout() {
        if (changingPassword || loggingOut || googleLinkController.isBusy()) {
            return;
        }
        AlertBox.hide(logoutErrorBox);
        AlertBox.setShown(logoutConfirmOverlay, true);
        profileScroll.setDisable(true);
        saveProfileButton.setDefaultButton(false);
        confirmLogoutButton.setDefaultButton(true);
        cancelLogoutButton.requestFocus();
    }

    @FXML
    private void onCancelLogout() {
        if (loggingOut) {
            return;
        }
        AlertBox.setShown(logoutConfirmOverlay, false);
        profileScroll.setDisable(false);
        confirmLogoutButton.setDefaultButton(false);
        saveProfileButton.setDefaultButton(nameField.isVisible());
        logoutButton.requestFocus();
    }

    @FXML
    private void onConfirmLogout() {
        if (loggingOut || !active) {
            return;
        }
        setLoggingOut(true);
        AlertBox.hide(logoutErrorBox);
        backgroundTasks.run(
                () -> {
                    sessions.logout();
                    return null;
                },
                ignored -> {
                    if (!sessions.isAuthenticated()) {
                        viewManager.show(View.LOGIN);
                    }
                },
                this::onLogoutFailed);
    }

    private void onLogoutFailed(Throwable failure) {
        if (!active) {
            return;
        }
        setLoggingOut(false);
        String message = "No se confirmó el cierre de sesión. Intenta de nuevo.";
        if (failure instanceof AuthenticationException authenticationFailure) {
            message = AuthMessages.forLogout(authenticationFailure);
        } else {
            AuthLog.unexpectedFailure("logout", failure);
        }
        AlertBox.show(
                logoutErrorBox,
                logoutErrorIconLabel,
                logoutErrorLabel,
                AlertBox.Kind.ERROR,
                message);
    }

    private void setLoggingOut(boolean busy) {
        loggingOut = busy;
        BusyButton.setBusy(confirmLogoutButton, busy, "Cerrando sesión…");
        cancelLogoutButton.setDisable(busy);
    }
}
