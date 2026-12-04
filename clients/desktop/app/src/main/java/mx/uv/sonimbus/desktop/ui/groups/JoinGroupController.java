package mx.uv.sonimbus.desktop.ui.groups;

import java.util.Objects;
import java.util.Optional;
import javafx.fxml.FXML;
import mx.uv.sonimbus.desktop.data.core.CoreApi;
import mx.uv.sonimbus.desktop.ui.common.CoreMessages;
import mx.uv.sonimbus.desktop.ui.common.TextFormDialogController;
import mx.uv.sonimbus.desktop.ui.navigation.Parameterized;

public class JoinGroupController implements Parameterized<GroupDialogParams> {

    static final int CODE_MAX = 64;

    private final CoreApi core;
    private GroupDialogParams params = new GroupDialogParams(group -> { });

    @FXML private TextFormDialogController formController;

    public JoinGroupController(CoreApi core) {
        this.core = Objects.requireNonNull(core);
    }

    @FXML
    private void initialize() {
        formController.configure(new TextFormDialogController.Copy(
                "Unirse a un grupo",
                "Escribe el código de invitación que te compartió un administrador del grupo.",
                "Código de invitación",
                "También puedes pegar el enlace de invitación completo.",
                "Unirse"), this::joinGroup);
    }

    @Override
    public Class<GroupDialogParams> parametersType() {
        return GroupDialogParams.class;
    }

    @Override
    public void setParameters(GroupDialogParams parameters) {
        this.params = Objects.requireNonNull(parameters);
    }

    private void joinGroup(String input) {
        String code = extractCode(input);
        if (code.isEmpty() || code.length() > CODE_MAX) {
            formController.showError("Escribe el código de invitación.");
            return;
        }
        formController.runSubmission("Uniéndote…", () -> core.joinGroup(code), params.onGroup(),
                error -> Optional.of(CoreMessages.forError(error)));
    }

    static String extractCode(String text) {
        if (text == null) {
            return "";
        }
        String value = text.strip().replaceAll("[/?#]+$", "");
        int slash = value.lastIndexOf('/');
        return slash >= 0 ? value.substring(slash + 1) : value;
    }
}
