package io.surfaceos.center;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/**
 * Starts the app's directory (sp7d waits for it), schedules the update
 * check, and until the user has opened the app once, shows a "finish
 * setting up" notification (choose the home screen, instant wake, ...).
 */
public class BootReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context c, Intent i) {
        Req.dir(c, "requests");
        Req.dir(c, "status");
        UpdateJob.schedule(c);
        if (c.getSharedPreferences("s", 0).getBoolean("welcomed", false)) return;
        NotificationManager nm = c.getSystemService(NotificationManager.class);
        nm.createNotificationChannel(new NotificationChannel("setup", "Setup",
                NotificationManager.IMPORTANCE_DEFAULT));
        PendingIntent pi = PendingIntent.getActivity(c, 0, new Intent(c, MainActivity.class),
                PendingIntent.FLAG_IMMUTABLE);
        nm.notify(2, new Notification.Builder(c, "setup")
                .setSmallIcon(android.R.drawable.ic_menu_manage)
                .setContentTitle("Finish setting up your Surface")
                .setContentText("Choose your home screen, instant wake and performance.")
                .setContentIntent(pi)
                .setAutoCancel(true)
                .build());
    }
}
