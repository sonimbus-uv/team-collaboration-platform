package mx.uv.sonimbus.desktop.data.reports;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

class ReportFilesTest {

    @TempDir
    Path directory;

    @Test
    void replacesTheChosenFileWithTheReceivedBytesAndRemovesTheTemporaryFile() throws IOException {
        Path destination = Files.writeString(directory.resolve("tareas.pdf"), "existing");
        byte[] document = {37, 80, 68, 70, 0, (byte) 255};

        assertEquals(destination, ReportFiles.save(destination, document));
        assertArrayEquals(document, Files.readAllBytes(destination));
        try (var files = Files.list(directory)) {
            assertEquals(List.of(destination), files.toList());
        }
    }
}
