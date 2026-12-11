package mx.uv.sonimbus.desktop.ui.projects;

import java.util.Optional;
import java.util.function.Consumer;
import mx.uv.sonimbus.desktop.data.api.ApiErrorKind;
import mx.uv.sonimbus.desktop.data.api.ApiException;
import mx.uv.sonimbus.desktop.data.core.CoreApi;
import mx.uv.sonimbus.desktop.data.core.CoreApi.Project;
import mx.uv.sonimbus.desktop.data.core.CoreApi.ProjectDraft;
import mx.uv.sonimbus.desktop.data.core.CoreApi.ProjectTask;
import mx.uv.sonimbus.desktop.data.core.CoreApi.TaskDraft;
import mx.uv.sonimbus.desktop.ui.common.CoreMessages;
import mx.uv.sonimbus.desktop.ui.common.TextFormDialogController;
import mx.uv.sonimbus.desktop.ui.common.TextFormDialogController.Copy;
import mx.uv.sonimbus.desktop.ui.common.TextFormDialogController.DatedForm;
import mx.uv.sonimbus.desktop.ui.common.TextFormDialogController.DatedInput;
import mx.uv.sonimbus.desktop.ui.common.TextFormDialogController.FieldLimits;
import mx.uv.sonimbus.desktop.ui.common.TextFormDialogController.Input;
import mx.uv.sonimbus.desktop.ui.navigation.ViewManager;

final class ProjectForms {

    private static final System.Logger LOG = System.getLogger(ProjectForms.class.getName());
    private static final FieldLimits PROJECT_LIMITS = new FieldLimits(100, 500);
    private static final FieldLimits TASK_LIMITS = new FieldLimits(200, 2000);

    private final CoreApi core;
    private final ViewManager views;

    ProjectForms(CoreApi core, ViewManager views) {
        this.core = core;
        this.views = views;
    }

    void editProject(String groupId, Project project, Consumer<Project> onSaved) {
        boolean creating = project == null;
        var copy = creating
                ? new Copy("Nuevo proyecto", "Crea un proyecto para organizar las tareas del grupo.",
                        "Nombre", "", "Crear proyecto")
                : new Copy("Editar proyecto", "", "Nombre", "", "Guardar cambios");
        var initial = creating ? initial("", "", null)
                : initial(project.name(), project.description(), project.targetDate());
        var spec = new DatedForm(copy, PROJECT_LIMITS, "Fecha objetivo (opcional)", initial);
        views.showDatedTextForm(spec, ProjectDates::today, (form, input) -> {
            String name = validName(form, input.fields().text());
            if (name == null) {
                return;
            }
            var draft = new ProjectDraft(name, input.fields().description(), input.date());
            form.runSubmission(creating ? "Creando…" : "Guardando…",
                    () -> creating ? core.createProject(groupId, draft) : core.updateProject(project.id(), draft),
                    onSaved, ProjectForms::nameFailure);
        });
    }

    void editTask(Project project, ProjectTask task, Consumer<ProjectTask> onSaved, Runnable onStale) {
        boolean creating = task == null;
        var copy = creating
                ? new Copy("Nueva tarea", "Añade una tarea al proyecto " + project.name() + ".",
                        "Título", "", "Crear tarea")
                : new Copy("Editar tarea", "", "Título", "", "Guardar cambios");
        var initial = creating ? initial("", "", null) : initial(task.title(), task.description(), task.dueDate());
        var spec = new DatedForm(copy, TASK_LIMITS, "Vencimiento (opcional)", initial);
        views.showDatedTextForm(spec, ProjectDates::today, (form, input) -> {
            String title = input.fields().text().strip();
            if (title.isEmpty()) {
                form.showError("Escribe el título de la tarea.");
                return;
            }
            var draft = new TaskDraft(title, input.fields().description(), input.date());
            form.runSubmission(creating ? "Creando…" : "Guardando…",
                    () -> creating ? core.createProjectTask(project.id(), draft) : core.updateTask(task, draft),
                    onSaved, error -> {
                        if (hasProblem(error, "/problems/version-conflict")
                                || hasProblem(error, "/problems/project-archived")) {
                            onStale.run();
                        }
                        return failureMessage(error);
                    });
        });
    }

    void finalizeProject(Project project, Consumer<Project> onFinalized) {
        var copy = new Copy("Finalizar proyecto",
                "El proyecto «" + project.name() + "» pasará a Finalizados y sus tareas serán de solo lectura.",
                "", "", "Finalizar");
        var confirmation = new FinalizationConfirmation();
        views.showTextConfirmation(copy, form -> {
            boolean confirmed = confirmation.openTasksConfirmed;
            form.runSubmission("Finalizando…", () -> core.finalizeProject(project.id(), confirmed),
                    onFinalized, confirmation::failure);
        });
    }

    void deleteProject(Project project, Runnable onDeleted) {
        var copy = new Copy("Eliminar proyecto",
                "El proyecto «" + project.name() + "» y sus tareas se moverán a la papelera.", "", "", "Eliminar");
        views.showTextConfirmation(copy, form -> form.runSubmission("Eliminando…", () -> {
            core.deleteProject(project.id());
            return project;
        }, ignored -> onDeleted.run(), ProjectForms::failureMessage));
    }

    void restoreProject(Project project, Consumer<Project> onRestored) {
        var copy = new Copy("Restaurar proyecto",
                "El proyecto volverá a Activos. Después podrás elegir una nueva fecha objetivo.",
                "Nombre", "", "Restaurar");
        views.showTextForm(copy, project.name(), (form, text) -> {
            String name = validName(form, text);
            if (name != null) {
                form.runSubmission("Restaurando…", () -> core.restoreProject(project.id(), name),
                        onRestored, ProjectForms::nameFailure);
            }
        });
    }

    void deleteTask(ProjectTask task, Runnable onDeleted) {
        var copy = new Copy("Eliminar tarea",
                "La tarea «" + task.title() + "» dejará de aparecer en el tablero.", "", "", "Eliminar");
        views.showTextConfirmation(copy, form -> form.runSubmission("Eliminando…", () -> {
            core.deleteTask(task);
            return task;
        }, ignored -> onDeleted.run(), ProjectForms::failureMessage));
    }

    private static DatedInput initial(String title, String description, String date) {
        return new DatedInput(new Input(title, description), ProjectDates.fromDate(date));
    }

    private static String validName(TextFormDialogController form, String text) {
        String name = text.strip();
        if (name.length() >= 2 && name.length() <= PROJECT_LIMITS.text()) {
            return name;
        }
        form.showError("Escribe un nombre de 2 a 100 caracteres.");
        return null;
    }

    private static Optional<String> nameFailure(Throwable error) {
        if (hasProblem(error, "/problems/conflict")) {
            return Optional.of("Ya existe un proyecto activo con ese nombre en el grupo. Elige otro nombre.");
        }
        return failureMessage(error);
    }

    static Optional<String> failureMessage(Throwable error) {
        if (hasProblem(error, "/problems/version-conflict")) {
            return Optional.of("La tarea cambió. Cierra este diálogo y vuelve a abrirla para usar los datos actualizados.");
        }
        if (hasProblem(error, "/problems/project-archived")) {
            return Optional.of("El proyecto está finalizado y sus tareas son de solo lectura.");
        }
        if (error instanceof ApiException api && api.kind() == ApiErrorKind.NOT_FOUND) {
            return Optional.of("El proyecto o la tarea ya no está disponible.");
        }
        LOG.log(System.Logger.Level.DEBUG, "La operación de proyectos o tareas no se completó", error);
        return Optional.of(CoreMessages.forError(error));
    }

    private static boolean hasProblem(Throwable error, String type) {
        return error instanceof ApiException api && api.problemType().filter(type::equals).isPresent();
    }

    private static final class FinalizationConfirmation {
        private boolean openTasksConfirmed;

        Optional<String> failure(Throwable error) {
            if (hasProblem(error, "/problems/open-tasks")) {
                openTasksConfirmed = true;
                return Optional.of("Hay tareas pendientes. Pulsa Finalizar de nuevo para confirmar el cierre.");
            }
            return failureMessage(error);
        }
    }
}
