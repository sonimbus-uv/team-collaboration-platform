package mx.uv.sonimbus.desktop.ui.profile;

import java.util.function.Consumer;
import mx.uv.sonimbus.desktop.data.core.Profile;

public record ProfileParams(Consumer<Profile> onProfileUpdated) {}
