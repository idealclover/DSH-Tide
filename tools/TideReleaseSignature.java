import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.security.PrivateKey;
import java.security.Signature;
import java.util.Arrays;
import java.util.Base64;

/** Use the same certificate that signed the APK. No password on the command line. */
class TideReleaseSignature {
    public static void main(String[] args) throws Exception {
        if (args.length != 2 || !args[1].matches("[0-9a-f]{64}")) {
            throw new IllegalArgumentException("Expected signing directory and APK signer SHA-256");
        }
        Path directory = Path.of(args[0]);
        char[] pass = Files.readString(directory.resolve("password")).strip().toCharArray();
        KeyStore store = KeyStore.getInstance("PKCS12");
        PrivateKey key;
        try (InputStream file = Files.newInputStream(directory.resolve("kite.p12"))) {
            store.load(file, pass);
            key = (PrivateKey) store.getKey("kite", pass);
        } finally {
            Arrays.fill(pass, '\0');
        }
        var cert = store.getCertificate("kite");
        byte[] hash = MessageDigest.getInstance("SHA-256").digest(cert.getEncoded());
        StringBuilder hex = new StringBuilder();
        for (byte b : hash) hex.append(String.format("%02x", b));
        if (!hex.toString().equals(args[1])) throw new IllegalArgumentException("APK signer mismatch");
        byte[] body = System.in.readNBytes(16385);
        if (body.length == 0 || body.length > 16384) throw new IllegalArgumentException("Manifest too large");
        byte[] domain = "DSH-Tide/Android/v1\n".getBytes(StandardCharsets.UTF_8);
        Signature signer = Signature.getInstance("SHA256withRSA");
        signer.initSign(key);
        signer.update(domain);
        signer.update(body);
        byte[] signature = signer.sign();
        signer.initVerify(cert);
        signer.update(domain);
        signer.update(body);
        if (!signer.verify(signature)) throw new IllegalStateException("Invalid signature");
        System.out.print(Base64.getEncoder().encodeToString(signature));
    }
}
