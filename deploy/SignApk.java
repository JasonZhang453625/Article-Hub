import java.nio.file.*;
import java.util.Properties;
import java.nio.charset.StandardCharsets;

// Read Java properties using the same escaping rules as Gradle. Never put
// passwords on the command line or in the build directory.
class SignApk {
    public static void main(String[] args) throws Exception {
        var keys = new Properties();
        try (var stream = Files.newInputStream(Path.of(args[1], "key.properties"))) {
            keys.load(stream);
        }
        var proc = new ProcessBuilder(args[0], "sign", "--ks",
                Path.of(args[1], "upload.jks").toString(),
                "--ks-key-alias", keys.getProperty("keyAlias"),
                "--ks-pass", "stdin", "--key-pass", "stdin",
                "--v4-signing-enabled", "false", "--out", args[3], args[2])
                .redirectOutput(ProcessBuilder.Redirect.DISCARD)
                .redirectError(ProcessBuilder.Redirect.INHERIT).start();
        try (var input = proc.getOutputStream()) {
            for (var key : new String[]{"storePassword", "keyPassword"}) {
                input.write((keys.getProperty(key) + "\n").getBytes(StandardCharsets.UTF_8));
            }
        }
        if (proc.waitFor() != 0) throw new IllegalStateException("APK signing failed");
    }
}
