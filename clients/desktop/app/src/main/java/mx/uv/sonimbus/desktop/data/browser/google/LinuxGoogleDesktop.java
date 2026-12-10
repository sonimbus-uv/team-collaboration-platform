package mx.uv.sonimbus.desktop.data.browser.google;

import java.io.IOException;
import java.net.URI;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.concurrent.TimeUnit;

final class LinuxGoogleDesktop {
    private static final String DESKTOP_FILE = "sonimbus-google-callback.desktop";
    private static final String SCHEME_HANDLER = "x-scheme-handler/sonimbus";

    private LinuxGoogleDesktop() {}

    static void register() throws IOException, InterruptedException {
        Path home = Path.of(System.getProperty("user.home"));
        Path applications = applicationsDirectory(System.getenv("XDG_DATA_HOME"), home);
        Path java = Path.of(System.getProperty("java.home"), "bin", "java").toAbsolutePath();

        Files.createDirectories(applications);
        Path entry = Files.createTempFile(applications, "sonimbus-google-", ".tmp");
        try {
            Files.writeString(entry, desktopEntry(java, GoogleCallbackLauncher.classPath(), home));
            Files.move(entry, applications.resolve(DESKTOP_FILE), StandardCopyOption.REPLACE_EXISTING);
        } finally {
            Files.deleteIfExists(entry);
        }

        setDefaultHandler();
    }

    private static void setDefaultHandler() throws IOException, InterruptedException {
        Process command = new ProcessBuilder("xdg-mime", "default", DESKTOP_FILE, SCHEME_HANDLER)
                .redirectOutput(ProcessBuilder.Redirect.DISCARD)
                .redirectError(ProcessBuilder.Redirect.DISCARD)
                .start();
        try {
            if (!command.waitFor(10, TimeUnit.SECONDS)) {
                throw new IOException("xdg-mime timed out registering Sonimbus");
            }
            if (command.exitValue() != 0) {
                throw new IOException("xdg-mime could not register Sonimbus");
            }
        } finally {
            if (command.isAlive()) {
                command.destroyForcibly();
            }
        }
    }

    static void open(URI url) throws IOException, InterruptedException {
        Process browser = new ProcessBuilder("xdg-open", url.toASCIIString())
                .redirectOutput(ProcessBuilder.Redirect.DISCARD)
                .redirectError(ProcessBuilder.Redirect.DISCARD)
                .start();
        if (browser.waitFor(1, TimeUnit.SECONDS) && browser.exitValue() != 0) {
            throw new IOException("xdg-open could not start the browser");
        }
    }

    static Path applicationsDirectory(String dataHome, Path home) {
        Path xdg = dataHome == null ? Path.of("") : Path.of(dataHome);
        return (xdg.isAbsolute() ? xdg : home.resolve(".local/share")).resolve("applications");
    }

    static String desktopEntry(Path java, Path classPath, Path home) throws IOException {
        return """
                [Desktop Entry]
                Type=Application
                Name=Sonimbus
                NoDisplay=true
                MimeType=%s;
                Exec=%s %s -cp %s %s %%u
                """.formatted(SCHEME_HANDLER, quote(java.toString()), quote("-Duser.home=" + home),
                quote(classPath.toString()), GoogleCallbackLauncher.class.getName());
    }

    private static String quote(String value) throws IOException {
        if (value.chars().anyMatch(Character::isISOControl)) {
            throw new IOException("Invalid path for a desktop entry");
        }
        String argument = value.replace("\\", "\\\\")
                .replace("\"", "\\\"")
                .replace("`", "\\`")
                .replace("$", "\\$")
                .replace("%", "%%");
        return '"' + argument.replace("\\", "\\\\") + '"';
    }
}
