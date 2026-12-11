package mx.uv.sonimbus.desktop.ui.projects;

import java.util.ArrayList;
import java.util.List;
import java.util.Objects;
import java.util.function.Function;
import javafx.fxml.FXML;
import javafx.geometry.Pos;
import javafx.scene.control.Button;
import javafx.scene.control.ComboBox;
import javafx.scene.control.ContextMenu;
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
import javafx.scene.layout.HBox;
import javafx.scene.layout.VBox;
import javafx.util.StringConverter;
import mx.uv.sonimbus.desktop.data.core.CoreApi;
import mx.uv.sonimbus.desktop.data.core.CoreApi.GroupMember;
import mx.uv.sonimbus.desktop.data.core.CoreApi.Project;
import mx.uv.sonimbus.desktop.data.core.CoreApi.ProjectList;
import mx.uv.sonimbus.desktop.data.core.CoreApi.ProjectTask;
import mx.uv.sonimbus.desktop.data.core.Group;
import mx.uv.sonimbus.desktop.ui.common.BackgroundTasks;
import mx.uv.sonimbus.desktop.domain.session.SessionService;
import mx.uv.sonimbus.desktop.ui.common.AlertBox;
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
    private final ProjectForms forms;
    private Group group;
    private List<GroupMember> members = List.of();
    private boolean membersLoaded;
    private List<ProjectTask> projectTasks = List.of();
    private long taskLoad;
    private long projectLoad;
    private boolean canManageProjects;
    private final SessionService sessions;
    private boolean loadingProjects;
    private boolean saving;
    private boolean closed;

    @FXML private Label projectsCountLabel;
    @FXML private ComboBox<ProjectList> projectScope;
    @FXML private ListView<Project> projectsList;
    @FXML private Button newProjectButton;
    @FXML private VBox boardBox;
    @FXML private ScrollPane boardScroll;
    @FXML private GridPane taskBoard;
    @FXML private Label projectNameLabel;
    @FXML private Label projectSummaryLabel;
    @FXML private Label projectDatesLabel;
    @FXML private GridPane assigneeFilterBox;
    @FXML private ComboBox<GroupMember> assigneeFilterCombo;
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
    @FXML private HBox noticeBox;
    @FXML private Label noticeIcon;

    public ProjectsController(CoreApi core, BackgroundTasks background, ViewManager views, SessionService sessions) {
        this.core = Objects.requireNonNull(core);
        this.background = Objects.requireNonNull(background);
        this.forms = new ProjectForms(this.core, Objects.requireNonNull(views));
        this.sessions = Objects.requireNonNull(sessions);
    }

    @FXML
    private void initialize() {
        projectsList.setCellFactory(ignored -> projectCell());
        projectScope.setCellFactory(ignored -> textCell(ProjectsController::scopeLabel));
        projectScope.setButtonCell(textCell(ProjectsController::scopeLabel));
        projectScope.getItems().setAll(ProjectList.ACTIVE, ProjectList.FINALIZED);
        projectScope.setValue(ProjectList.ACTIVE);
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
        loadProjects(null);
        loadProjectPermissions();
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

    private void loadProjectPermissions() {
        background.run(() -> core.listGroupRoles(group.id()), roles -> {
            if (!closed) {
                canManageProjects = roles.stream().filter(role -> role.role().equals(group.role()))
                        .anyMatch(role -> role.allows("manage_projects"));
                if (canManageProjects) {
                    projectScope.getItems().add(ProjectList.TRASH);
                }
                updateControls();
                projectsList.refresh();
                renderTasks();
            }
        }, this::showError);
    }

    private void loadProjects(String preferredProjectId) {
        if (closed) {
            return;
        }
        long request = ++projectLoad;
        ProjectList scope = projectScope.getValue();
        loadingProjects = true;
        updateControls();
        background.run(() -> scope == ProjectList.ACTIVE ? core.listProjects(group.id()) : core.listProjects(group.id(), scope),
                projects -> {
            if (!closed && request == projectLoad) {
                loadingProjects = false;
                projectsList.getItems().setAll(projects);
                updateProjectCount();
                Project next = projects.stream().filter(p -> p.id().equals(preferredProjectId)).findFirst()
                        .or(() -> projects.stream().findFirst()).orElse(null);
                Project previous = selectedProject();
                projectsList.getSelectionModel().select(next);
                if (Objects.equals(previous, next)) {
                    showProject(next);
                }
                updateControls();
            }
        }, error -> {
            if (!closed && request == projectLoad) {
                loadingProjects = false;
                updateControls();
                showError(error);
            }
        });
    }

    @FXML
    private void onProjectScopeChanged() {
        if (group != null) {
            setNotice(null);
            projectsList.getItems().clear();
            updateProjectCount();
            loadProjects(null);
        }
    }

    @FXML
    private void onRefreshProjects() {
        setNotice(null);
        Project current = selectedProject();
        loadProjects(current == null ? null : current.id());
    }

    @FXML
    private void onNewProject() {
        forms.editProject(group.id(), null, project -> loadProjects(project.id()));
    }

    @FXML
    private void onAddPendingTask() {
        createTask(TaskStatus.PENDING);
    }

    @FXML
    private void onAddInProgressTask() {
        createTask(TaskStatus.IN_PROGRESS);
    }

    private void createTask(TaskStatus initialStatus) {
        Project project = selectedProject();
        if (!isWritable(project)) {
            return;
        }
        forms.editTask(project, null, task -> {
            if (!closed && initialStatus == TaskStatus.IN_PROGRESS) {
                setSaving(true);
                changeStatus(project, task, initialStatus, true);
            } else {
                refreshAfterSave(project);
            }
        }, this::onRefreshProjects);
    }

    private void showProject(Project project) {
        boolean selected = project != null;
        boardBox.setVisible(selected);
        boardBox.setManaged(selected);
        noProjectLabel.setVisible(!selected);
        noProjectLabel.setManaged(!selected);
        noProjectLabel.setText(emptyProjectMessage());
        boolean showTasks = selected && project.deletedAt() == null;
        AlertBox.setShown(assigneeFilterBox, showTasks);
        AlertBox.setShown(taskBoard, showTasks);
        projectTasks = List.of();
        renderTasks();
        updateControls();
        if (selected) {
            projectNameLabel.setText(project.name());
            projectSummaryLabel.setText(project.description());
            projectDatesLabel.setText(projectDates(project));
        }
        if (showTasks) {
            loadTasks(project);
        }
    }

    private String emptyProjectMessage() {
        return switch (projectScope.getValue()) {
            case ACTIVE -> "Todavía no hay proyectos activos.";
            case FINALIZED -> "Todavía no hay proyectos finalizados.";
            case TRASH -> "La papelera está vacía.";
        };
    }

    private static String scopeLabel(ProjectList scope) {
        return switch (scope) {
            case ACTIVE -> "Activos";
            case FINALIZED -> "Finalizados";
            case TRASH -> "Papelera";
        };
    }

    private static String projectDates(Project project) {
        var dates = new ArrayList<String>();
        addTimestamp(dates, "Creación", project.createdAt());
        dates.add("Fecha objetivo: " + ProjectDates.date(project.targetDate()));
        addTimestamp(dates, "Finalización", project.completionTime());
        addTimestamp(dates, "Eliminación", project.deletedAt());
        return String.join(" · ", dates);
    }

    private static void addTimestamp(List<String> dates, String label, String value) {
        if (value != null) {
            dates.add(label + ": " + ProjectDates.timestamp(value));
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
            private final Label dates = new Label();
            private final MenuButton statusButton = new MenuButton("Acciones");
            private final VBox row = new VBox(4, title, assignee, dates, statusButton);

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
                dates.getStyleClass().add("hint-text");
                dates.setWrapText(true);
                dates.setMinWidth(0);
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
                var datesText = new ArrayList<String>();
                addTimestamp(datesText, "Creación", task.createdAt());
                if (task.dueDate() != null) {
                    datesText.add("Vence: " + ProjectDates.date(task.dueDate()));
                }
                dates.setText(String.join(" · ", datesText));
                AlertBox.setShown(dates, !datesText.isEmpty());
                statusButton.setAccessibleText("Acciones para " + task.title());
                statusButton.getItems().setAll(taskActions(task));
                AlertBox.setShown(statusButton, !statusButton.getItems().isEmpty());
                setGraphic(row);
            }
        };
    }

    private List<MenuItem> taskActions(ProjectTask task) {
        Project selected = selectedProject();
        if (!isWritable(selected)) {
            return List.of();
        }
        List<MenuItem> options = new ArrayList<>();
        if (mayActOnTask(task.assigneeId())) {
            options.add(menuAction("Editar tarea", () -> forms.editTask(selected, task,
                    saved -> refreshAfterSave(selected), () -> refreshAfterSave(selected))));
            options.add(new SeparatorMenuItem());
            for (TaskStatus status : TaskStatus.values()) {
                addStatusAction(options, task, status);
            }
        }
        if (group.isAdmin()) {
            options.add(menuAction("Eliminar tarea", () -> forms.deleteTask(task, () -> refreshAfterSave(selected))));

            Menu assignment = new Menu("Asignar responsable");
            assignment.setDisable(!membersLoaded);
            assignment.getItems().add(assigneeOption(task, WITHOUT_ASSIGNEE));
            members.forEach(member -> assignment.getItems().add(assigneeOption(task, member)));
            options.add(new SeparatorMenuItem());
            options.add(assignment);
        }
        return options;
    }

    private void addStatusAction(List<MenuItem> options, ProjectTask task, TaskStatus status) {
        if (!status.value.equals(task.status())) {
            options.add(menuAction("Cambiar a " + status.label, () -> {
                Project project = selectedProject();
                if (isWritable(project) && !saving) {
                    setSaving(true);
                    changeStatus(project, task, status, false);
                }
            }));
        }
    }

    private boolean mayActOnTask(String memberId) {
        return group.isAdmin() || sessions.accountId().filter(id -> id.equals(memberId)).isPresent();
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
                        setNotice("La tarea se creó como pendiente. No se pudo cambiar su estado.", AlertBox.Kind.ERROR);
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
        Project selected = selectedProject();
        boolean canModifyProjects = canManageProjects && group.archivedAt() == null;
        boolean canCreateTask = isWritable(selected);
        boolean taskDisabled = saving || loadingProjects || !canCreateTask;
        AlertBox.setShown(newProjectButton, canModifyProjects && projectScope.getValue() == ProjectList.ACTIVE);
        newProjectButton.setDisable(saving || loadingProjects);
        projectsList.setDisable(saving || loadingProjects);
        projectScope.setDisable(saving);
        AlertBox.setShown(addPendingTaskButton, canCreateTask);
        AlertBox.setShown(addInProgressTaskButton, canCreateTask && group.isAdmin());
        addPendingTaskButton.setDisable(taskDisabled);
        addInProgressTaskButton.setDisable(taskDisabled);
    }

    private boolean isWritable(Project project) {
        return group != null && group.archivedAt() == null && project != null
                && project.deletedAt() == null && project.completionTime() == null;
    }

    private ListCell<Project> projectCell() {
        return new ListCell<>() {
            @Override
            protected void updateItem(Project project, boolean empty) {
                super.updateItem(project, empty);
                if (getContextMenu() != null) {
                    getContextMenu().hide();
                }
                setText(empty || project == null ? null : project.name());
                List<MenuItem> actions = empty ? List.of() : projectActions(project);
                setContextMenu(actions.isEmpty() ? null : new ContextMenu(actions.toArray(MenuItem[]::new)));
            }
        };
    }

    private List<MenuItem> projectActions(Project project) {
        if (!canManageProjects || group.archivedAt() != null || project == null) {
            return List.of();
        }
        if (project.deletedAt() != null) {
            return List.of(menuAction("Restaurar proyecto", () -> forms.restoreProject(project, restored -> {
                onRefreshProjects();
                setNotice("El proyecto restaurado ya está disponible en Activos.");
            })));
        }
        var actions = new ArrayList<MenuItem>();
        if (isWritable(project)) {
            actions.add(menuAction("Editar proyecto",
                    () -> forms.editProject(group.id(), project, saved -> loadProjects(saved.id()))));
            actions.add(menuAction("Finalizar proyecto",
                    () -> forms.finalizeProject(project, saved -> onRefreshProjects())));
        }
        actions.add(menuAction("Eliminar proyecto", () -> forms.deleteProject(project, this::onRefreshProjects)));
        return actions;
    }

    private static MenuItem menuAction(String text, Runnable action) {
        var item = new MenuItem(text);
        item.setOnAction(event -> action.run());
        return item;
    }

    private void showError(Throwable error) {
        if (!closed) {
            ProjectForms.failureMessage(error).ifPresent(message -> setNotice(message, AlertBox.Kind.ERROR));
        }
    }

    private void setNotice(String message) {
        setNotice(message, AlertBox.Kind.SUCCESS);
    }

    private void setNotice(String message, AlertBox.Kind kind) {
        if (message == null) {
            AlertBox.hide(noticeBox);
        } else {
            AlertBox.show(noticeBox, noticeIcon, noticeLabel, kind, message);
        }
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
