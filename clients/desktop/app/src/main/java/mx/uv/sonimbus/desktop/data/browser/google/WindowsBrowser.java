package mx.uv.sonimbus.desktop.data.browser.google;

import java.awt.Desktop;
import java.io.IOException;
import java.net.URI;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;

final class WindowsBrowser {

    @FunctionalInterface
    interface BrowserAction {
        void open(URI url) throws IOException;
    }

    private WindowsBrowser() {}

    static void open(URI url) throws IOException {
        open(url, WindowsBrowser::openDefault, WindowsBrowser::openEdge);
    }

    static void open(URI url, BrowserAction preferred, BrowserAction fallback) throws IOException {
        try {
            preferred.open(url);
        } catch (IOException | UnsupportedOperationException | SecurityException preferredFailure) {
            try {
                fallback.open(url);
            } catch (IOException | SecurityException fallbackFailure) {
                preferredFailure.addSuppressed(fallbackFailure);
                throw new IOException("Windows could not launch a browser", preferredFailure);
            }
        }
    }

    private static void openDefault(URI url) throws IOException {
        if (!Desktop.isDesktopSupported() || !Desktop.getDesktop().isSupported(Desktop.Action.BROWSE)) {
            throw new IOException("Default browser integration is unavailable");
        }
        Desktop.getDesktop().browse(url);
    }

    private static void openEdge(URI url) throws IOException {
        for (String variable : List.of("ProgramFiles(x86)", "ProgramFiles")) {
            String directory = System.getenv(variable);
            if (directory == null || directory.isBlank()) {
                continue;
            }
            Path executable = Path.of(directory, "Microsoft", "Edge", "Application", "msedge.exe");
            if (executable.isAbsolute() && Files.isRegularFile(executable)) {
                new ProcessBuilder(executable.toString(), url.toASCIIString()).start();
                return;
            }
        }
        throw new IOException("Microsoft Edge is unavailable");
    }
}
