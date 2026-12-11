package io.surfaceos.center;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.job.JobInfo;
import android.app.job.JobParameters;
import android.app.job.JobScheduler;
import android.app.job.JobService;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.os.Handler;
import android.os.Looper;

import java.util.Map;

/** Daily update check (on an unmetered network); notifies when one is out. */
public class UpdateJob extends JobService {
    private static final int ID = 1;

    static void schedule(Context c) {
        JobScheduler js = c.getSystemService(JobScheduler.class);
        if (js.getPendingJob(ID) != null) return;
        js.schedule(new JobInfo.Builder(ID, new ComponentName(c, UpdateJob.class))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_UNMETERED)
                .setPeriodic(24L * 3600 * 1000)
                .setPersisted(true)
                .build());
    }

    @Override
    public boolean onStartJob(JobParameters p) {
        Req.send(this, "check-update", "");
        // sp7d answers within seconds; look once after 30 s
        new Handler(Looper.getMainLooper()).postDelayed(() -> {
            Map<String, String> s = Req.status(this, "update");
            if ("available".equals(s.get("state"))) notify(this, s.getOrDefault("latest", "An update"));
            jobFinished(p, false);
        }, 30000);
        return true;
    }

    @Override
    public boolean onStopJob(JobParameters p) {
        return true;
    }

    static void notify(Context c, String version) {
        NotificationManager nm = c.getSystemService(NotificationManager.class);
        nm.createNotificationChannel(new NotificationChannel("updates", "System updates",
                NotificationManager.IMPORTANCE_DEFAULT));
        PendingIntent pi = PendingIntent.getActivity(c, 0, new Intent(c, MainActivity.class),
                PendingIntent.FLAG_IMMUTABLE);
        nm.notify(1, new Notification.Builder(c, "updates")
                .setSmallIcon(android.R.drawable.stat_sys_download_done)
                .setContentTitle("SurfaceOS update available")
                .setContentText(version + " is ready to install.")
                .setContentIntent(pi)
                .setAutoCancel(true)
                .build());
    }
}
