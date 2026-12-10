package mx.uv.sonimbus.desktop.ui.profile;

import javafx.animation.PauseTransition;
import javafx.beans.binding.Bindings;
import javafx.fxml.FXML;
import javafx.scene.control.Button;
import javafx.scene.control.ComboBox;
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
import javafx.util.Duration;

import mx.uv.sonimbus.desktop.data.api.ApiException;
import mx.uv.sonimbus.desktop.data.core.CoreApi;
import mx.uv.sonimbus.desktop.data.core.Profile;
import mx.uv.sonimbus.desktop.data.logging.AuthLog;
import mx.uv.sonimbus.desktop.domain.password.ChangePasswordRequest;
import mx.uv.sonimbus.desktop.domain.password.PasswordError;
import mx.uv.sonimbus.desktop.domain.password.PasswordException;
import mx.uv.sonimbus.desktop.domain.password.PasswordService;
import mx.uv.sonimbus.desktop.domain.registration.RegistrationValidator;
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
import mx.uv.sonimbus.desktop.ui.common.TextFormDialogController;
import mx.uv.sonimbus.desktop.ui.navigation.Parameterized;
import mx.uv.sonimbus.desktop.ui.navigation.View;
import mx.uv.sonimbus.desktop.ui.navigation.ViewManager;

import java.util.Arrays;
import java.util.Objects;
import java.util.Optional;
import java.util.UUID;
import java.util.function.Consumer;

public class ProfileController implements Parameterized<ProfileParams> {

    private static final int DISPLAY_NAME_MAX = 100;
    private static final double TWO_COLUMN_WIDTH = 780;
    private static final Duration PROFILE_SAVED_DISPLAY_TIME = Duration.seconds(4);

    private final CoreApi core;
    private final SessionService sessions;
    private final PasswordService passwords;
    private boolean changingPassword;
    private final BackgroundTasks backgroundTasks;
    private final ViewManager viewManager;
    private final PauseTransition profileSavedTimeout = new PauseTransition(PROFILE_SAVED_DISPLAY_TIME);
    private boolean loggingOut;
    private boolean active = true;
    private boolean savingProfile;
    private UUID contactAttempt;
    private String pendingContactAddress;
    private boolean contactBusy;
    private String displayName = "";
    private Avatar avatar = Avatar.NONE;

    private enum Avatar {
        NONE(null, "Sin avatar", ""), SUN("sun", "Sol", "☀"), MOUNTAIN("mountain", "Montaña", "⛰"),
        WAVE("wave", "Ola", "🌊"), LEAF("leaf", "Hoja", "🍃"), MOON("moon", "Luna", "☾"),
        STAR("star", "Estrella", "★");

        private final String id;
        private final String label;
        private final String symbol;

        Avatar(String id, String label, String symbol) {
            this.id = id;
            this.label = label;
            this.symbol = symbol;
        }

        static Avatar byId(String id) {
            return Arrays.stream(values()).filter(item -> Objects.equals(item.id, id))
                    .findFirst().orElse(NONE);
        }

        @Override
        public String toString() {
            return this == NONE ? label : symbol + " " + label;
        }
    }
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
    @FXML private ComboBox<Avatar> avatarChoice;
    @FXML private Button editProfileButton;
    @FXML private FlowPane profileEditActions;
    @FXML private Button saveProfileButton;
    @FXML private Button discardProfileButton;
    @FXML private Button contactEmailButton;
    @FXML private Button resendContactButton;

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
        avatarChoice.getItems().setAll(Avatar.values());
        profileSavedTimeout.setOnFinished(event -> AlertBox.hide(profileSavedBox));
        editProfileButton.setDisable(true);
        if (sessions.isAuthenticated()) {
            loadContactEmail();
            backgroundTasks.run(core::myAuthProfile, profile -> {
                if (active) {
                    profile.ifPresent(this::showProfile);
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
                                profileSavedTimeout.stop();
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
        avatarInitialsLabel.setText(avatar == Avatar.NONE ? Initials.of(displayName) : avatar.symbol);
    }

    private void showProfile(Profile profile) {
        avatar = Avatar.byId(profile.avatarId());
        showDisplayName(profile.displayName());
    }

    @FXML
    private void onBack() {
        viewManager.closeContent();
    }

    @FXML
    private void onEditProfile() {
        nameField.setText(displayName);
        avatarChoice.setValue(avatar);
        profileSavedTimeout.stop();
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
        Avatar selectedAvatar = Objects.requireNonNullElse(avatarChoice.getValue(), Avatar.NONE);
        if (name.equals(displayName) && selectedAvatar == avatar) {
            setEditingProfile(false);
            editProfileButton.requestFocus();
            return;
        }
        setSavingProfile(true);
        backgroundTasks.run(() -> core.saveAuthProfile(name, selectedAvatar.id), this::onProfileSaved, failure -> {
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
            showProfile(profile);
            setEditingProfile(false);
            AlertBox.setShown(profileSavedBox, true);
            profileSavedTimeout.playFromStart();
            editProfileButton.requestFocus();
        }
    }

    private void showProfileError(String message) {
        profileErrorLabel.setText(message);
        AlertBox.setShown(profileErrorBox, true);
    }

    private void setEditingProfile(boolean editing) {
        AlertBox.setShown(nameField, editing);
        AlertBox.setShown(avatarChoice, editing);
        AlertBox.setShown(displayNameLabel, !editing);
        AlertBox.setShown(editProfileButton, !editing);
        AlertBox.setShown(profileEditActions, editing);
        saveProfileButton.setDefaultButton(editing);
    }

    private void setSavingProfile(boolean busy) {
        savingProfile = busy;
        nameField.setEditable(!busy);
        avatarChoice.setDisable(busy);
        discardProfileButton.setDisable(busy);
        BusyButton.setBusy(saveProfileButton, busy, "Guardando…");
    }

    private void loadContactEmail() {
        backgroundTasks.run(core::authContactEmail, contact -> {
            if (active) {
                if (contact.contactEmailVerified()) {
                    showVerifiedContact(contact.contactEmail());
                } else {
                    AlertBox.setShown(contactEmailButton, true);
                }
            }
        }, failure -> {
            if (active && sessions.isAuthenticated()) {
                showProfileError(contactError(failure));
            }
        });
    }

    @FXML
    private void onContactEmail() {
        withContactTask(core::authContactEmail, contact -> {
            if (contact.contactEmailVerified()) {
                showVerifiedContact(contact.contactEmail());
                return;
            }
            var form = new TextFormDialogController.Copy("Verificar correo de contacto",
                    "Enviaremos un código a tu correo.", "Correo electrónico", "", "Solicitar código");
            viewManager.showTextForm(form, (dialog, input) -> {
                String email = RegistrationValidator.normalizeEmail(input);
                if (!RegistrationValidator.isValidEmailFormat(email)) {
                    dialog.showError("Introduce un correo válido.");
                    return;
                }
                dialog.runSubmission("Solicitando…", () -> core.requestContactCode(email),
                        attempt -> attempt.ifPresentOrElse(id -> verifyContact(id, email),
                                () -> showVerifiedContact(email)),
                        failure -> Optional.of(contactError(failure)));
            });
        });
    }

    @FXML
    private void onResendContact() {
        UUID attempt = contactAttempt;
        if (attempt != null) {
            String email = pendingContactAddress;
            withContactTask(() -> core.resendContactCode(attempt), id -> verifyContact(id, email));
        }
    }

    private void verifyContact(UUID attempt, String email) {
        if (!active) {
            return;
        }
        contactAttempt = attempt;
        pendingContactAddress = email;
        AlertBox.setShown(resendContactButton, true);
        var form = new TextFormDialogController.Copy("Confirmar correo de contacto",
                "Introduce el código de tu correo. Puedes volver al perfil para solicitar otro.",
                "Código", "8 dígitos", "Verificar");
        viewManager.showTextForm(form, (dialog, input) -> {
            String code = input.strip();
            if (!code.matches("[0-9]{8}")) {
                dialog.showError("Introduce los ocho dígitos del código.");
                return;
            }
            dialog.runSubmission("Verificando…", () -> {
                core.verifyContactCode(attempt, code);
                return email;
            }, this::showVerifiedContact,
                    failure -> Optional.of(contactError(failure)));
        });
    }

    private void showVerifiedContact(String email) {
        if (active) {
            contactAttempt = null;
            pendingContactAddress = null;
            AlertBox.setShown(resendContactButton, false);
            AlertBox.setShown(contactEmailButton, false);
            if (email != null) {
                emailLabel.textProperty().unbind();
                emailLabel.setText(email);
            }
        }
    }

    private <T> void withContactTask(BackgroundTasks.Work<T> work, Consumer<T> result) {
        if (contactBusy || !sessions.isAuthenticated()) {
            return;
        }
        setContactBusy(true);
        backgroundTasks.run(work, value -> {
            if (active) {
                setContactBusy(false);
                result.accept(value);
            }
        }, failure -> {
            if (active) {
                setContactBusy(false);
                showProfileError(contactError(failure));
            }
        });
    }

    private void setContactBusy(boolean busy) {
        contactBusy = busy;
        contactEmailButton.setDisable(busy);
        resendContactButton.setDisable(busy);
    }

    private String contactError(Throwable failure) {
        if (failure instanceof ApiException apiError) {
            return switch (apiError.problemType().orElse("")) {
                case "/problems/invalid-verification-code" -> "El código es incorrecto o caducó.";
                case "/problems/contact-email-in-use" -> "Ese correo ya está verificado en otra cuenta.";
                case "/problems/contact-email-change-not-supported" -> "El correo de contacto ya está verificado.";
                case "/problems/auth-unavailable" -> "La verificación del correo de contacto no está disponible.";
                default -> CoreMessages.forError(failure);
            };
        }
        return CoreMessages.forError(failure);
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
