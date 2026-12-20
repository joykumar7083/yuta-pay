package com.yuta.yuta_pay

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.os.Build
import android.os.SystemClock
import android.provider.Telephony
import androidx.core.app.NotificationCompat
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.Locale

class SmsStore(context: Context) : SQLiteOpenHelper(context, "yuta_pay.db", null, 1) {
    companion object { const val PREFS = "yuta_pay_prefs" }
    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL("CREATE TABLE sms (id INTEGER PRIMARY KEY AUTOINCREMENT, sender TEXT, body TEXT, sim TEXT, ts INTEGER, synced INTEGER DEFAULT 0)")
    }
    override fun onUpgrade(db: SQLiteDatabase, o: Int, n: Int) {}
    fun save(sender: String, body: String, sim: String, ts: Long): Long =
        writableDatabase.insert("sms", null, ContentValues().apply {
            put("sender", sender); put("body", body); put("sim", sim); put("ts", ts); put("synced", 0)
        })
    fun pending(): List<Map<String, String>> {
        val out = mutableListOf<Map<String, String>>()
        readableDatabase.rawQuery("SELECT id,sender,body,sim,ts FROM sms WHERE synced=0 ORDER BY id ASC LIMIT 100", null).use { c ->
            while (c.moveToNext()) out.add(mapOf(
                "id" to c.getLong(0).toString(), "sender" to c.getString(1),
                "body" to c.getString(2), "sim" to (c.getString(3) ?: "Sim1"),
                "ts" to c.getLong(4).toString()))
        }
        return out
    }
    fun markSynced(id: String) =
        writableDatabase.execSQL("UPDATE sms SET synced=1 WHERE id=?", arrayOf(id))
    fun isSynced(id: Long): Boolean =
        readableDatabase.rawQuery("SELECT synced FROM sms WHERE id=?", arrayOf(id.toString())).use {
            it.moveToFirst() && it.getInt(0) == 1
        }
    fun records(): List<Map<String, Any>> {
        val out = mutableListOf<Map<String, Any>>()
        readableDatabase.rawQuery("SELECT id,sender,body,ts,synced FROM sms ORDER BY id DESC LIMIT 200", null).use { c ->
            while (c.moveToNext()) out.add(mapOf(
                "id" to c.getLong(0), "sender" to c.getString(1), "body" to c.getString(2),
                "ts" to c.getLong(3), "synced" to (c.getInt(4) == 1)))
        }
        return out
    }
}

object SmsSync {
    // Server sender whitelist (21 providers) - only these SMS ever leave the phone.
    private val whitelist = listOf(
        "bkash", "nagad", "16216", "upay", "tap", "islamibank", "ibbl", "cellfin",
        "01847348685", "01847-348685", "16259", "pathaopay", "tallypay", "dgepay",
        "09638900800", "09638-900800", "city bank", "citybank", "bracbank", "brac bank",
        "dhaka bank", "bank asia", "ab bank", "ebl", "ucb", "janata", "prime bank"
    )
    fun isWhitelisted(sender: String): Boolean {
        val s = sender.lowercase(Locale.ROOT).replace(" ", "")
        return whitelist.any { s.contains(it.replace(" ", "")) }
    }
    fun monitoring(ctx: Context): Boolean =
        ctx.getSharedPreferences(SmsStore.PREFS, Context.MODE_PRIVATE)
            .getBoolean("monitoring", false)

    fun syncAsync(ctx: Context) {
        val app = ctx.applicationContext
        Thread { sync(app) }.start()
    }

    @Synchronized
    fun sync(ctx: Context): Int {
        if (!monitoring(ctx)) return 0
        val prefs = ctx.getSharedPreferences(SmsStore.PREFS, Context.MODE_PRIVATE)
        val endpoint = prefs.getString("endpoint", "").orEmpty()
        val token = prefs.getString("token", "").orEmpty()
        if (endpoint.isBlank() || token.isBlank()) return 0
        val store = SmsStore(ctx)
        val items = store.pending()
        if (items.isEmpty()) { store.close(); return 0 }
        var done = 0
        try {
            val arr = JSONArray()
            for (it in items) arr.put(JSONObject().apply {
                put("id", it["id"]); put("sender", it["sender"])
                put("message", it["body"]); put("simSlot", it["sim"])
                put("timestamp", it["ts"]?.toLongOrNull() ?: System.currentTimeMillis())
            })
            val body = listOf(
                "action-companion" to "sms-transmit-bulk",
                "token" to token, "sms_list" to arr.toString()
            ).joinToString("&") { "${enc(it.first)}=${enc(it.second)}" }
            val conn = (URL(endpoint).openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"; connectTimeout = 20000; readTimeout = 20000
                doOutput = true
                setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
            }
            val resp = try {
                conn.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
                (if (conn.responseCode in 200..299) conn.inputStream else conn.errorStream)
                    ?.bufferedReader()?.use { it.readText() }.orEmpty()
            } finally { conn.disconnect() }
            if (Regex("\"status\"\\s*:\\s*(\"?true\"?|1)").containsMatchIn(resp)) {
                for (it in items) { store.markSynced(it["id"]!!); done++ }
            }
        } catch (_: Exception) {
            // stays queued, retry alarm will try again
        } finally { store.close() }
        return done
    }

    private fun enc(v: String) = URLEncoder.encode(v, "UTF-8")

    private fun retryIntent(ctx: Context): PendingIntent {
        var flags = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= 23) flags = flags or PendingIntent.FLAG_IMMUTABLE
        return PendingIntent.getBroadcast(ctx, 7414, Intent(ctx, RetryReceiver::class.java), flags)
    }
    fun scheduleRetry(ctx: Context) {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        am.setInexactRepeating(AlarmManager.ELAPSED_REALTIME_WAKEUP,
            SystemClock.elapsedRealtime() + 15 * 60 * 1000L, 15 * 60 * 1000L, retryIntent(ctx))
    }
    fun cancelRetry(ctx: Context) {
        (ctx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager)?.cancel(retryIntent(ctx))
    }

    fun notify(ctx: Context, id: Long, sender: String, synced: Boolean) {
        val nm = ctx.getSystemService(NotificationManager::class.java) ?: return
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel(
                "yuta_pay_alerts", "Payment SMS", NotificationManager.IMPORTANCE_DEFAULT))
        }
        var flags = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= 23) flags = flags or PendingIntent.FLAG_IMMUTABLE
        val open = PendingIntent.getActivity(ctx, (id % 100000).toInt() + 1000,
            Intent(ctx, MainActivity::class.java).apply {
                this.flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }, flags)
        nm.notify((id % 100000).toInt() + 1000,
            NotificationCompat.Builder(ctx, "yuta_pay_alerts")
                .setSmallIcon(android.R.drawable.ic_dialog_email)
                .setContentTitle("Payment SMS - $sender")
                .setContentText(if (synced) "Gateway-te pathano hoyeche" else "Queue-te ache, auto jabe")
                .setAutoCancel(true).setContentIntent(open).build())
    }
}

class SmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        if (!SmsSync.monitoring(context)) return
        val parts = Telephony.Sms.Intents.getMessagesFromIntent(intent) ?: return
        if (parts.isEmpty()) return
        val sender = parts.first().originatingAddress.orEmpty()
        if (!SmsSync.isWhitelisted(sender)) return
        val body = parts.joinToString("") { it.messageBody.orEmpty() }.trim()
        val subId = intent.getIntExtra("subscription", -1)
        val sim = if (subId == 1) "Sim2" else "Sim1"
        val id = SmsStore(context).save(sender, body, sim, System.currentTimeMillis())
        SmsSync.scheduleRetry(context)
        val pending = goAsync()
        val app = context.applicationContext
        Thread {
            try {
                SmsSync.sync(app)
                SmsSync.notify(app, id, sender, SmsStore(app).isSynced(id))
            } finally { pending.finish() }
        }.start()
    }
}

class RetryReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (!SmsSync.monitoring(context)) return
        val pending = goAsync(); val app = context.applicationContext
        Thread { try { SmsSync.sync(app) } finally { pending.finish() } }.start()
    }
}

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action != Intent.ACTION_BOOT_COMPLETED) return
        if (!SmsSync.monitoring(context)) return
        SmsSync.scheduleRetry(context)
        SmsSync.syncAsync(context)
    }
}
