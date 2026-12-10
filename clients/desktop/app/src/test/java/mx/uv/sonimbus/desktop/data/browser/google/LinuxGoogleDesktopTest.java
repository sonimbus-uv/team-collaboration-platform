package mx.uv.sonimbus.desktop.data.browser.google;

import org.junit.jupiter.api.Test;

import java.nio.file.Path;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

class LinuxGoogleDesktopTest {
    @Test
    void choosesTheUserApplicationsDirectory() {
        Path home = Path.of("user-home").toAbsolutePath();
        Path custom = home.resolve("custom-share");

        assertEquals(custom.resolve("applications"),
                LinuxGoogleDesktop.applicationsDirectory(custom.toString(), home));
        for (String unset : new String[] {null, "", "relative-share"}) {
            assertEquals(home.resolve(".local/share/applications"),
                    LinuxGoogleDesktop.applicationsDirectory(unset, home));
        }
    }

    @Test
    void quotesPathsAndPassesTheCallbackAsOneUri() throws Exception {
        String entry = LinuxGoogleDesktop.desktopEntry(
                Path.of("jdk with spaces", "bin", "java"),
                Path.of("Sonimbus $workspace 100%", "app.jar"),
                Path.of("profile with spaces"));

        assertTrue(entry.contains("MimeType=x-scheme-handler/sonimbus;\n"));
        assertTrue(entry.contains("\"-Duser.home=profile with spaces\""));
        assertTrue(entry.contains("Sonimbus \\\\$workspace 100%%"));
        assertTrue(entry.endsWith(" " + GoogleCallbackLauncher.class.getName() + " %u\n"));
        assertFalse(entry.contains("/bin/sh"));
    }
}
