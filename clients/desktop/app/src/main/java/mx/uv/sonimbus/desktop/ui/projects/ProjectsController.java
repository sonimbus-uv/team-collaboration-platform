package mx.uv.sonimbus.desktop.ui.projects;

import java.util.ArrayList;
import java.util.List;
import java.util.Objects;
import java.util.Optional;
import java.util.function.Function;
import javafx.fxml.FXML;
import javafx.geometry.Pos;
import javafx.scene.control.Button;
import javafx.scene.control.ComboBox;
import javafx.scene.control.Label;
import javafx.scene.control.ListCell;
import javafx.scene.control.ListView;
import javafx.scene.control.Menu;
import javafx.scene.control.MenuButton;
import javafx.scene.control.MenuItem;
import javafx.scene.control.SeparatorMenuItem;
import javafx.scene.control.ScrollPane;
import javafx.scene.layout.ColumnConstraints;
import javafx.scene.layout.GridPane;
import javafx.scene.layout.VBox;
import javafx.util.StringConverter;
import mx.uv.sonimbus.desktop.data.api.ApiErrorKind;
import mx.uv.sonimbus.desktop.data.api.ApiException;
import mx.uv.sonimbus.desktop.data.core.CoreApi;
import mx.uv.sonimbus.desktop.data.core.CoreApi.GroupMember;
import mx.uv.sonimbus.desktop.data.core.CoreApi.Project;
import mx.uv.sonimbus.desktop.data.core.CoreApi.ProjectTask;
import mx.uv.sonimbus.desktop.data.core.Group;
import mx.uv.sonimbus.desktop.ui.common.BackgroundTasks;
import mx.uv.sonimbus.desktop.ui.common.CoreMessages;
import mx.uv.sonimbus.desktop.ui.common.TextFormDialogController;
import mx.uv.sonimbus.desktop.ui.navigation.Parameterized;
import mx.uv.sonimbus.desktop.ui.navigation.ViewManager;

public final class ProjectsController implements Parameterized<Group> {

    private enum TaskStatus {
        PENDING("pending", "Pendiente"),
        IN_PROGRESS("in_progress", "En progreso"),
        DONE("done", "Completada");

        private final String value;
        private final String label;

        TaskStatus(String value, String label) {
            this.value = value;
            this.label = label;
        }
    }

    private static final GroupMember ALL_MEMBERS = new GroupMember(null, "Todos");
    private static final GroupMember WITHOUT_ASSIGNEE = new GroupMember(null, "Sin responsable");

    private final CoreApi core;
    private final BackgroundTasks background;
    private final ViewManager views;
    private Group group;
    private List<GroupMember> members = List.of();
    private boolean membersLoaded;
    private List<ProjectTask> projectTasks = List.of();
    private long taskLoad;
    private boolean loadingProjects;
    private boolean saving;
    private boolean closed;

    @FXML private Label projectsCountLabel;
    @FXML private ListView<Project> projectsList;
    @FXML private Button newProjectButton;
    @FXML private VBox boardBox;
    @FXML private ScrollPane boardScroll;
    @FXML private GridPane taskBoard;
    @FXML private Label projectNameLabel;
    @FXML private Label projectSummaryLabel;
    @FXML private ComboBox<GroupMember> assigneeFilterCombo;
    @FXML private Button newTaskButton;
    @FXML private Label pendingCountLabel;
    @FXML private ListView<ProjectTask> pendingTasksList;
    @FXML private Button addPendingTaskButton;
    @FXML private Label inProgressCountLabel;
    @FXML private ListView<ProjectTask> inProgressTasksList;
    @FXML private Button addInProgressTaskButton;
    @FXML private Label completedCountLabel;
    @FXML private ListView<ProjectTask> completedTasksList;
    @FXML private Label noProjectLabel;
    @FXML private Label noticeLabel;

    public ProjectsController(CoreApi core, BackgroundTasks background, ViewManager views) {
        this.core = Objects.requireNonNull(core);
        this.background = Objects.requireNonNull(background);
        this.views = Objects.requireNonNull(views);
    }

    @FXML
    private void initialize() {
        projectsList.setCellFactory(ignored -> textCell(Project::name));
        projectsList.getSelectionModel().selectedItemProperty().addListener(
                (observable, previous, selected) -> showProject(selected));
        projectsList.sceneProperty().addListener((observable, previous, scene) -> {
            if (previous != null && scene == null) {
                closed = true;
            }
        });
        pendingTasksList.setCellFactory(ignored -> taskCell());
        inProgressTasksList.setCellFactory(ignored -> taskCell());
        completedTasksList.setCellFactory(ignored -> taskCell());
        assigneeFilterCombo.getItems().setAll(ALL_MEMBERS, WITHOUT_ASSIGNEE);
        assigneeFilterCombo.setValue(ALL_MEMBERS);
        assigneeFilterCombo.setConverter(new StringConverter<>() {
            @Override
            public String toString(GroupMember member) {
                if (member == null) {
                    return "";
                }
                return memberName(member);
            }

            @Override
            public GroupMember fromString(String text) {
                throw new UnsupportedOperationException();
            }
        });
        List<ColumnConstraints> columns = List.copyOf(taskBoard.getColumnConstraints());
        boardScroll.widthProperty().addListener((observable, previous, width) -> {
            boolean compact = width.doubleValue() < 540;
            if (compact != (taskBoard.getColumnConstraints().size() == 1)) {
                arrangeBoard(columns, compact);
            }
        });
        showProject(null);
    }

    private void arrangeBoard(List<ColumnConstraints> columns, boolean compact) {
        if (compact) {
            ColumnConstraints column = new ColumnConstraints();
            column.setPercentWidth(100);
            taskBoard.getColumnConstraints().setAll(column);
        } else {
            taskBoard.getColumnConstraints().setAll(columns);
        }
        for (int index = 0; index < taskBoard.getChildren().size(); index++) {
            GridPane.setColumnIndex(taskBoard.getChildren().get(index), compact ? 0 : index);
            GridPane.setRowIndex(taskBoard.getChildren().get(index), compact ? index : 0);
        }
    }

    @Override
    public Class<Group> parametersType() {
        return Group.class;
    }

    @Override
    public void setParameters(Group group) {
        this.group = Objects.requireNonNull(group);
        loadingProjects = true;
        updateControls();
        background.run(() -> core.listProjects(group.id()), projects -> {
            if (!closed) {
                loadingProjects = false;
                projectsList.getItems().setAll(projects);
                updateProjectCount();
                projectsList.getSelectionModel().selectFirst();
                updateControls();
            }
        }, error -> {
            if (!closed) {
                loadingProjects = false;
                updateControls();
                showError(error);
            }
        });
        background.run(() -> core.listGroupMembers(group.id()), members -> {
            if (!closed) {
                this.members = List.copyOf(members);
                membersLoaded = true;
                assigneeFilterCombo.getItems().addAll(members);
                renderTasks();
            }
        }, error -> {
            if (!closed) {
                assigneeFilterCombo.setAccessibleHelp("No se pudo consultar la lista de responsables.");
            }
        });
    }

    @FXML
    private void onNewProject() {
        var copy = new TextFormDialogController.Copy("Nuevo proyecto", "Crea un proyecto para organizar las tareas del grupo.",
                "Nombre", "", "Crear proyecto");
        views.showTextFormWithDescription(copy, 100, 500, (form, input) -> {
            String name = input.text().strip();
            if (name.length() < 2) {
                form.showError("Escribe un nombre de al menos 2 caracteres.");
                return;
            }
            form.runSubmission("Creando…", () -> core.createProject(group.id(), name, input.description()),
                    project -> {
                        if (!closed) {
                            projectsList.getItems().add(project);
                            updateProjectCount();
                            projectsList.getSelectionModel().select(project);
                        }
                    }, error -> Optional.of(failureMessage(error)));
        });
    }

    @FXML
    private void onNewTask() {
        createTask(TaskStatus.PENDING);
    }

    @FXML
    private void onAddPendingTask() {
        onNewTask();
    }

    @FXML
    private void onAddInProgressTask() {
        createTask(TaskStatus.IN_PROGRESS);
    }

    private void createTask(TaskStatus initialStatus) {
        Project project = selectedProject();
        if (project == null) {
            return;
        }
        var copy = new TextFormDialogController.Copy("Nueva tarea", "Añade una tarea al proyecto " + project.name() + ".",
                "Título", "", "Crear tarea");
        views.showTextFormWithDescription(copy, 200, 2000, (form, input) -> {
            String title = input.text().strip();
            if (title.isEmpty()) {
                form.showError("Escribe el título de la tarea.");
                return;
            }
            form.runSubmission("Creando…", () -> core.createProjectTask(project.id(), title, input.description()),
                    task -> {
                        if (!closed && initialStatus == TaskStatus.IN_PROGRESS) {
                            setSaving(true);
                            changeStatus(project, task, initialStatus, true);
                        } else {
                            refreshAfterSave(project);
                        }
                    }, error -> Optional.of(failureMessage(error)));
        });
    }

    private void showProject(Project project) {
        boolean selected = project != null;
        boardBox.setVisible(selected);
        boardBox.setManaged(selected);
        noProjectLabel.setVisible(!selected);
        noProjectLabel.setManaged(!selected);
        projectTasks = List.of();
        renderTasks();
        updateControls();
        if (selected) {
            projectNameLabel.setText(project.name());
            projectSummaryLabel.setText(project.description());
            loadTasks(project);
        }
    }

    private void loadTasks(Project project) {
        long request = ++taskLoad;
        background.run(() -> core.listProjectTasks(project.id()), tasks -> {
            if (!closed && request == taskLoad && project.equals(selectedProject())) {
                projectTasks = tasks;
                renderTasks();
            }
        }, error -> {
            if (request == taskLoad && project.equals(selectedProject())) {
                showError(error);
            }
        });
    }

    @FXML
    private void onAssigneeFilterChanged() {
        renderTasks();
    }

    private void renderTasks() {
        GroupMember filter = assigneeFilterCombo.getValue();
        List<ProjectTask> visible = projectTasks.stream()
                .filter(task -> filter == null || filter == ALL_MEMBERS
                        || Objects.equals(filter.userId(), task.assigneeId()))
                .toList();
        renderColumn(visible, TaskStatus.PENDING, pendingTasksList, pendingCountLabel);
        renderColumn(visible, TaskStatus.IN_PROGRESS, inProgressTasksList, inProgressCountLabel);
        renderColumn(visible, TaskStatus.DONE, completedTasksList, completedCountLabel);
    }

    private void renderColumn(List<ProjectTask> tasks, TaskStatus status, ListView<ProjectTask> list, Label count) {
        list.getItems().setAll(tasks.stream().filter(task -> status.value.equals(task.status())).toList());
        count.setText(Integer.toString(list.getItems().size()));
        count.setAccessibleText(status.label + ": " + count.getText());
    }

    private ListCell<ProjectTask> taskCell() {
        return new ListCell<>() {
            private final Label title = new Label();
            private final Label assignee = new Label();
            private final MenuButton statusButton = new MenuButton("Acciones");
            private final VBox row = new VBox(4, title, assignee, statusButton);

            {
                row.setAlignment(Pos.TOP_LEFT);
                title.setMinWidth(0);
                title.setWrapText(true);
                row.getStyleClass().add("task-card");
                row.maxWidthProperty().bind(widthProperty().subtract(20));
                title.getStyleClass().add("task-title");
                assignee.setWrapText(true);
                assignee.setMinWidth(0);
                assignee.getStyleClass().add("hint-text");
                statusButton.getStyleClass().addAll("button-secondary", "button-compact");
            }

            @Override
            protected void updateItem(ProjectTask task, boolean empty) {
                super.updateItem(task, empty);
                if (empty || task == null) {
                    setGraphic(null);
                    return;
                }
                title.setText(task.title());
                assignee.setText(assigneeName(task));
                statusButton.setAccessibleText("Acciones para " + task.title());
                statusButton.getItems().setAll(taskActions(task));
                setGraphic(row);
            }
        };
    }

    private List<MenuItem> taskActions(ProjectTask task) {
        List<MenuItem> options = new ArrayList<>();
        for (TaskStatus status : TaskStatus.values()) {
            if (!status.value.equals(task.status())) {
                MenuItem move = new MenuItem("Cambiar a " + status.label);
                move.setOnAction(event -> {
                    Project project = selectedProject();
                    if (project != null && !saving) {
                        setSaving(true);
                        changeStatus(project, task, status, false);
                    }
                });
                options.add(move);
            }
        }
        Menu assignment = new Menu("Asignar responsable");
        assignment.setDisable(!membersLoaded);
        assignment.getItems().add(assigneeOption(task, WITHOUT_ASSIGNEE));
        members.forEach(member -> assignment.getItems().add(assigneeOption(task, member)));
        options.add(new SeparatorMenuItem());
        options.add(assignment);
        return options;
    }

    private MenuItem assigneeOption(ProjectTask task, GroupMember member) {
        MenuItem item = new MenuItem(memberName(member));
        item.setDisable(Objects.equals(member.userId(), task.assigneeId()));
        item.setOnAction(event -> {
            Project project = selectedProject();
            if (project != null && !saving) {
                setSaving(true);
                background.run(() -> core.assignTask(task, member.userId()),
                        saved -> refreshAfterSave(project), error -> {
                            refreshAfterSave(project);
                            showError(error);
                        });
            }
        });
        return item;
    }

    private String assigneeName(ProjectTask task) {
        if (task.assigneeId() == null) {
            return WITHOUT_ASSIGNEE.displayName();
        }
        return members.stream().filter(member -> task.assigneeId().equals(member.userId()))
                .findFirst().map(ProjectsController::memberName).orElse("Responsable sin identificar");
    }

    private static String memberName(GroupMember member) {
        return member.displayName() == null || member.displayName().isBlank()
                ? "Miembro " + member.userId().substring(0, Math.min(8, member.userId().length()))
                : member.displayName();
    }

    private void changeStatus(Project project, ProjectTask task, TaskStatus status, boolean justCreated) {
        background.run(() -> core.changeTaskStatus(task, status.value), changed -> refreshAfterSave(project),
                error -> {
                    refreshAfterSave(project);
                    if (justCreated && !closed) {
                        setNotice("La tarea se creó como pendiente. No se pudo cambiar su estado.");
                    } else {
                        showError(error);
                    }
                });
    }

    private void refreshAfterSave(Project project) {
        if (!closed) {
            setSaving(false);
            loadTasks(project);
        }
    }

    private void updateProjectCount() {
        projectsCountLabel.setText("PROYECTOS (" + projectsList.getItems().size() + ")");
    }

    private Project selectedProject() {
        return projectsList.getSelectionModel().getSelectedItem();
    }

    private void setSaving(boolean saving) {
        this.saving = saving;
        if (saving) {
            setNotice(null);
        }
        updateControls();
    }

    private void updateControls() {
        boolean readOnly = group == null || group.archivedAt() != null;
        Project selected = selectedProject();
        boolean taskDisabled = saving || readOnly || selected == null || selected.archivedAt() != null;
        newProjectButton.setDisable(saving || loadingProjects || readOnly);
        projectsList.setDisable(saving);
        newTaskButton.setDisable(taskDisabled);
        addPendingTaskButton.setDisable(taskDisabled);
        boolean canStartTask = group != null && group.isAdmin();
        addInProgressTaskButton.setVisible(canStartTask);
        addInProgressTaskButton.setManaged(canStartTask);
        addInProgressTaskButton.setDisable(taskDisabled);
    }

    private void showError(Throwable error) {
        if (!closed) {
            setNotice(failureMessage(error));
        }
    }

    private static String failureMessage(Throwable error) {
        return error instanceof ApiException api && api.kind() == ApiErrorKind.CONFLICT
                ? "El proyecto o la tarea cambió. Vuelve a intentarlo con los datos actualizados."
                : CoreMessages.forError(error);
    }

    private void setNotice(String message) {
        noticeLabel.setText(message);
        noticeLabel.setVisible(message != null);
        noticeLabel.setManaged(message != null);
    }

    private static <T> ListCell<T> textCell(Function<T, String> text) {
        return new ListCell<>() {
            @Override
            protected void updateItem(T item, boolean empty) {
                super.updateItem(item, empty);
                setText(empty || item == null ? null : text.apply(item));
            }
        };
    }
}
