package io.surfaceos.center;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.res.Configuration;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.ScrollView;
import android.widget.TextView;

import java.util.Map;

/** Surface Center: updates, home app, instant wake, performance, boot. */
public class MainActivity extends Activity {
    private final Handler handler = new Handler(Looper.getMainLooper());
    private TextView updateText;
    private ProgressBar updateBar;
    private Button updateButton;
    private LinearLayout root;
    private boolean night;

    private static final int[] LINGER = {0, 2, 5, 10, 20, 30, 60, -1};
    private static final String[] LINGER_LABEL = {
        "Sleep at once", "2 min", "5 min", "10 min", "20 min", "30 min", "1 hour", "Never sleep"};

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        night = (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK)
                == Configuration.UI_MODE_NIGHT_YES;
        if (checkSelfPermission("android.permission.POST_NOTIFICATIONS") != 0) {
            requestPermissions(new String[] {"android.permission.POST_NOTIFICATIONS"}, 1);
        }
        getSharedPreferences("s", 0).edit().putBoolean("welcomed", true).apply();
        UpdateJob.schedule(this);
        build();
    }

    @Override
    protected void onResume() {
        super.onResume();
        handler.post(poll);
    }

    @Override
    protected void onPause() {
        super.onPause();
        handler.removeCallbacks(poll);
    }

    private int dp(int v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }

    private int color(int res) {
        return getColor(res);
    }

    private void build() {
        ScrollView scroll = new ScrollView(this);
        root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        int pad = dp(24);
        root.setPadding(pad, dp(32), pad, dp(48));
        scroll.addView(root);
        // keep the column readable on a 12" tablet
        LinearLayout center = new LinearLayout(this);
        center.setGravity(Gravity.CENTER_HORIZONTAL);
        scroll.setLayoutParams(new LinearLayout.LayoutParams(Math.min(dp(760),
                getResources().getDisplayMetrics().widthPixels), ViewGroup.LayoutParams.MATCH_PARENT));
        center.addView(scroll);
        setContentView(center);

        TextView title = new TextView(this);
        title.setText("Surface Center");
        title.setTextSize(34);
        title.setTypeface(Typeface.create("sans-serif", Typeface.NORMAL));
        root.addView(title);
        TextView sub = new TextView(this);
        sub.setText(Req.prop("ro.surfaceos.version", "SurfaceOS") + "  ·  "
                + Req.prop("ro.product.model") + "  ·  Android " + Req.prop("ro.build.version.release"));
        sub.setAlpha(0.7f);
        sub.setPadding(0, dp(4), 0, dp(16));
        root.addView(sub);

        // --- updates
        LinearLayout c = card("System update");
        updateText = text(c, "Checking…");
        updateBar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        updateBar.setMax(100);
        updateBar.setVisibility(View.GONE);
        c.addView(updateBar);
        updateButton = button(c, "Check for updates", v -> onUpdateButton());
        Req.send(this, "check-update", "");

        // --- home screen
        c = card("Home screen");
        text(c, "Lawnchair is a Pixel-style launcher with icon packs, at-a-glance and deep "
                + "customisation. Launcher3 is the BlissOS launcher with the desktop taskbar.");
        RadioGroup g = new RadioGroup(this);
        String cur = Req.prop("persist.sys.sp7.launcher", Req.prop("ro.surfaceos.default_launcher", "lawnchair"));
        RadioButton lc = radio(g, "Lawnchair (Pixel style)", 1);
        RadioButton l3 = radio(g, "Launcher3 (BlissOS)", 2);
        (cur.equals("launcher3") ? l3 : lc).setChecked(true);
        c.addView(g);
        CheckBox recents = new CheckBox(this);
        recents.setText("Lawnchair also draws recents and gesture animations (experimental, restart needed)");
        recents.setChecked("1".equals(Req.prop("persist.sys.sp7.launcher_recents")));
        c.addView(recents);
        button(c, "Apply", v -> {
            boolean law = g.getCheckedRadioButtonId() == 1;
            Req.send(this, "launcher", law ? (recents.isChecked() ? "lawnchair --recents" : "lawnchair") : "launcher3");
            toast("Home app changed");
        });

        // --- instant wake
        c = card("Instant wake");
        text(c, "After the screen turns off, SurfaceOS stays fully awake for a while so it "
                + "wakes instantly, then sleeps (Wi-Fi stays connected). Longer = more battery "
                + "used with the screen off.");
        RadioGroup lg = new RadioGroup(this);
        String lcur = Req.prop("persist.sys.sp7.linger_min", Req.prop("ro.surfaceos.default_linger_min", "10"));
        for (int i = 0; i < LINGER.length; i++) {
            RadioButton r = radio(lg, LINGER_LABEL[i], 100 + i);
            if (String.valueOf(LINGER[i]).equals(lcur)) r.setChecked(true);
        }
        lg.setOnCheckedChangeListener((gr, id) -> Req.send(this, "linger", String.valueOf(LINGER[id - 100])));
        c.addView(lg);

        // --- performance
        c = card("Performance and heat");
        text(c, "Cool: lower power limits, the back of the tablet stays cool. Balanced: "
                + "Windows-like. Performance: highest sustained speed, gets warm.");
        RadioGroup pg = new RadioGroup(this);
        String pcur = Req.prop("persist.sys.sp7.profile", "balanced");
        String[] pv = {"cool", "balanced", "performance"};
        String[] pl = {"Cool", "Balanced", "Performance"};
        for (int i = 0; i < pv.length; i++) {
            RadioButton r = radio(pg, pl[i], 200 + i);
            if (pv[i].equals(pcur)) r.setChecked(true);
        }
        pg.setOnCheckedChangeListener((gr, id) -> Req.send(this, "profile", pv[id - 200]));
        c.addView(pg);

        // --- wi-fi
        c = card("Wi-Fi region");
        text(c, "The Wi-Fi card needs your country to use every 5 GHz channel. "
                + "Detected from your language unless set here (two letters, e.g. AU, US, DE).");
        EditText cc = new EditText(this);
        cc.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS);
        cc.setText(Req.prop("persist.sys.sp7.wifi_country"));
        cc.setHint("Automatic");
        c.addView(cc);
        button(c, "Set region", v -> {
            String s = cc.getText().toString().trim().toUpperCase();
            if (s.matches("[A-Z]{2}")) {
                Req.send(this, "wifi-country", s);
                toast("Wi-Fi region: " + s);
            } else {
                toast("Two letters, e.g. AU");
            }
        });

        // --- windows
        c = card("Windows");
        text(c, "Restart straight into Windows once. Next time the boot menu appears as usual.");
        button(c, "Restart into Windows", v -> new AlertDialog.Builder(this)
                .setTitle("Restart into Windows?")
                .setMessage("Save your work first.")
                .setPositiveButton("Restart", (d, w) -> Req.send(this, "reboot-windows", ""))
                .setNegativeButton("Cancel", null).show());
    }

    private void onUpdateButton() {
        Map<String, String> s = Req.status(this, "update");
        String st = s.getOrDefault("state", "");
        switch (st) {
            case "available":
            case "error":
                if (st.equals("error") && !s.containsKey("latest")) {
                    Req.send(this, "check-update", "");
                    break;
                }
                new AlertDialog.Builder(this)
                        .setTitle("Install " + s.getOrDefault("latest", "the update") + "?")
                        .setMessage("The update downloads and installs into the other system slot "
                                + "while you keep working. Restart when it is done; if the new "
                                + "version fails to start, the tablet goes back to this one.")
                        .setPositiveButton("Install", (d, w) -> Req.send(this, "install-update", ""))
                        .setNegativeButton("Later", null).show();
                break;
            case "downloading":
            case "verifying":
            case "installing":
                Req.send(this, "cancel-update", "");
                break;
            case "done":
                Req.send(this, "reboot", "");
                break;
            default:
                Req.send(this, "check-update", "");
        }
    }

    private final Runnable poll = new Runnable() {
        @Override
        public void run() {
            Map<String, String> s = Req.status(MainActivity.this, "update");
            String st = s.getOrDefault("state", "checking");
            String msg = s.getOrDefault("message", "");
            String latest = s.getOrDefault("latest", "");
            boolean busy = st.equals("downloading") || st.equals("verifying") || st.equals("installing");
            updateBar.setVisibility(busy ? View.VISIBLE : View.GONE);
            try {
                updateBar.setProgress(Integer.parseInt(s.getOrDefault("progress", "0")));
            } catch (NumberFormatException ignored) {
            }
            switch (st) {
                case "uptodate":
                    updateText.setText("Up to date (" + latest + ").");
                    updateButton.setText("Check again");
                    break;
                case "available":
                    long mb = 0;
                    try {
                        mb = Long.parseLong(s.getOrDefault("size", "0")) / 1048576;
                    } catch (NumberFormatException ignored) {
                    }
                    updateText.setText(latest + " is available (" + mb + " MB).");
                    updateButton.setText("Download and install");
                    break;
                case "done":
                    updateText.setText(latest + " is installed. Restart to use it.");
                    updateButton.setText("Restart now");
                    break;
                case "error":
                    updateText.setText(msg);
                    updateButton.setText(latest.isEmpty() ? "Try again" : "Retry install");
                    break;
                default:
                    if (busy) {
                        updateText.setText(msg + "  " + s.getOrDefault("progress", "0") + "%");
                        updateButton.setText("Cancel");
                    } else {
                        updateText.setText("Checking…");
                        updateButton.setText("Check for updates");
                    }
            }
            handler.postDelayed(this, 1000);
        }
    };

    // ------------------------------------------------------------ widgets
    private LinearLayout card(String title) {
        LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        int p = dp(20);
        c.setPadding(p, p, p, p);
        GradientDrawable bg = new GradientDrawable();
        bg.setCornerRadius(dp(28));
        bg.setColor(color(night ? android.R.color.system_neutral1_800 : android.R.color.system_neutral1_50));
        c.setBackground(bg);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(16);
        root.addView(c, lp);
        TextView t = new TextView(this);
        t.setText(title);
        t.setTextSize(20);
        t.setTextColor(color(night ? android.R.color.system_accent1_200 : android.R.color.system_accent1_600));
        t.setPadding(0, 0, 0, dp(8));
        c.addView(t);
        return c;
    }

    private TextView text(LinearLayout parent, String s) {
        TextView t = new TextView(this);
        t.setText(s);
        t.setTextSize(15);
        t.setAlpha(0.85f);
        t.setPadding(0, 0, 0, dp(8));
        parent.addView(t);
        return t;
    }

    private Button button(LinearLayout parent, String s, View.OnClickListener l) {
        Button b = new Button(this);
        b.setText(s);
        b.setAllCaps(false);
        b.setOnClickListener(l);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(8);
        parent.addView(b, lp);
        return b;
    }

    private RadioButton radio(RadioGroup g, String s, int id) {
        RadioButton r = new RadioButton(this);
        r.setText(s);
        r.setId(id);
        r.setMinHeight(dp(48));
        g.addView(r);
        return r;
    }

    private void toast(String s) {
        android.widget.Toast.makeText(this, s, android.widget.Toast.LENGTH_SHORT).show();
    }
}
