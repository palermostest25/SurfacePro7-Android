package io.surfaceos.center;

import android.content.Context;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileOutputStream;
import java.io.FileReader;
import java.io.InputStreamReader;
import java.util.HashMap;
import java.util.Map;

/**
 * Talks to sp7d, the root helper: a request is a file in our own external
 * files directory (requests/ACTION, content = argument); sp7d answers in
 * status/ACTION as key=value lines. No permissions needed on either side.
 */
final class Req {
    private Req() {}

    static File dir(Context c, String sub) {
        File d = new File(c.getExternalFilesDir(null), sub);
        d.mkdirs();
        return d;
    }

    static void send(Context c, String action, String arg) {
        File dir = dir(c, "requests");
        File tmp = new File(dir, action + ".tmp");
        try (FileOutputStream o = new FileOutputStream(tmp)) {
            o.write((arg == null ? "" : arg).getBytes());
        } catch (Exception e) {
            return;
        }
        // sp7d watches for files moved in, so the content is complete
        tmp.renameTo(new File(dir, action));
    }

    static Map<String, String> status(Context c, String action) {
        Map<String, String> m = new HashMap<>();
        File f = new File(dir(c, "status"), action);
        if (!f.exists()) return m;
        try (BufferedReader r = new BufferedReader(new FileReader(f))) {
            String l;
            while ((l = r.readLine()) != null) {
                int i = l.indexOf('=');
                if (i > 0) m.put(l.substring(0, i), l.substring(i + 1));
            }
        } catch (Exception ignored) {
        }
        return m;
    }

    static String prop(String name) {
        try {
            Process p = Runtime.getRuntime().exec(new String[] {"getprop", name});
            try (BufferedReader r = new BufferedReader(new InputStreamReader(p.getInputStream()))) {
                String s = r.readLine();
                return s == null ? "" : s.trim();
            }
        } catch (Exception e) {
            return "";
        }
    }

    static String prop(String name, String def) {
        String v = prop(name);
        return v.isEmpty() ? def : v;
    }
}
