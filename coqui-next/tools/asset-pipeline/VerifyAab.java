import java.io.OutputStream;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.jar.JarFile;
import java.util.regex.Pattern;

/** Forces the JAR verifier to check every signed AAB entry, including the embedded web assets. */
class VerifyAab {
    private static final Pattern SIGNATURE_FILE = Pattern.compile(
        "META-INF/(MANIFEST\\.MF|[^/]+\\.(SF|RSA|DSA|EC))", Pattern.CASE_INSENSITIVE);

    public static void main(String[] args) throws Exception {
        int checked = 0;
        java.security.CodeSigner[] signers = null;
        try (var bundle = new JarFile(Path.of(args[0]).toFile(), true)) {
            var entries = bundle.entries();
            while (entries.hasMoreElements()) {
                var entry = entries.nextElement();
                if (entry.isDirectory() || SIGNATURE_FILE.matcher(entry.getName()).matches()) continue;
                try (var bytes = bundle.getInputStream(entry)) {
                    bytes.transferTo(OutputStream.nullOutputStream());
                }
                var entrySigners = entry.getCodeSigners();
                if (entrySigners == null || entrySigners.length == 0) {
                    throw new SecurityException("Unsigned AAB file: " + entry.getName());
                }
                if (signers == null) signers = entrySigners;
                if (!Arrays.equals(signers, entrySigners)) {
                    throw new SecurityException("Inconsistent AAB signing: " + entry.getName());
                }
                checked++;
            }
        }
        if (checked == 0) throw new SecurityException("No signed AAB files");
        System.out.println(checked);
    }
}
