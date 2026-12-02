package com.nadi.travel_alarm

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.Ringtone
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.NotificationCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun provideFlutterEngine(context: Context): FlutterEngine? {
        return FlutterEngineCache.getInstance()
            .get(TravelAlarmApplication.ENGINE_ID)
    }

    override fun shouldDestroyEngineWithHost(): Boolean = false

    companion object {
        private const val RINGTONE_CHANNEL = "com.nadi.travel_alarm/ringtone"
        private const val NOTIFICATION_CHANNEL = "com.nadi.travel_alarm/notifications"
        private const val LOCATION_CHANNEL = "com.nadi.travel_alarm/location"
        private const val RINGTONE_PREFERENCES = "travel_alarm_settings"
        private const val RINGTONE_URI_KEY = "ringtone_uri"
        private const val RINGTONE_PICKER_REQUEST = 7042
        private const val NOTIFICATION_PERMISSION_REQUEST = 7043
        private const val BACKGROUND_LOCATION_PERMISSION_REQUEST = 7044
        private const val TRACKING_NOTIFICATION_CHANNEL_ID = "travel_alarm_trip_progress"
        private const val ARRIVAL_NOTIFICATION_CHANNEL_ID = "travel_alarm_arrival"
        private const val TRACKING_NOTIFICATION_ID = 75415
        private const val ARRIVAL_NOTIFICATION_ID = 75416
        private var activeRingtone: Ringtone? = null
        private var displayedArrivalKey: String? = null
        internal var isMainActivityVisible = false

        internal fun stopSharedRingtone() {
            activeRingtone?.stop()
            activeRingtone = null
        }
    }

    private var ringtonePickerReply: MethodChannel.Result? = null
    private var notificationPermissionReply: MethodChannel.Result? = null
    private var backgroundLocationPermissionReply: MethodChannel.Result? = null
    private var fullScreenPermissionReply: MethodChannel.Result? = null

    override fun onResume() {
        super.onResume()
        isMainActivityVisible = true
        val reply = fullScreenPermissionReply ?: return
        fullScreenPermissionReply = null
        reply.success(canUseFullScreenIntent())
    }

    override fun onPause() {
        isMainActivityVisible = false
        super.onPause()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, RINGTONE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getRingtoneInfo" -> result.success(getRingtoneInfo())
                    "selectRingtone" -> openRingtonePicker(result)
                    "playRingtone" -> playRingtone(looping = true, result = result)
                    "previewRingtone" -> playRingtone(looping = false, result = result)
                    "stopRingtone" -> {
                        stopRingtone()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NOTIFICATION_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestPermission" -> requestNotificationPermission(result)
                    "openSettings" -> openNotificationSettings(result)
                    "canUseFullScreenIntent" -> result.success(canUseFullScreenIntent())
                    "requestFullScreenIntentAccess" ->
                        requestFullScreenIntentAccess(result)
                    "updateTrackingNotification" -> {
                        val title = call.argument<String>("title")
                        val text = call.argument<String>("text")
                        if (title == null || text == null) {
                            result.error(
                                "invalid_notification",
                                "A title and text are required.",
                                null
                            )
                        } else {
                            updateTrackingNotification(title, text)
                            result.success(null)
                        }
                    }
                    "clearTrackingNotification" -> {
                        getSystemService(NotificationManager::class.java)
                            .cancel(TRACKING_NOTIFICATION_ID)
                        result.success(null)
                    }
                    "clearArrivalNotification" -> {
                        clearArrivalNotification()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LOCATION_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestBackgroundLocationPermission" ->
                        requestBackgroundLocationPermission(result)
                    "openMapAttribution" -> {
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://www.openstreetmap.org/copyright")))
                        result.success(null)
                    }
                    "requestIgnoreBatteryOptimizations" ->
                        requestIgnoreBatteryOptimizations(result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun requestIgnoreBatteryOptimizations(result: MethodChannel.Result) {
        try {
            val powerManager = getSystemService(PowerManager::class.java)
            if (powerManager != null &&
                powerManager.isIgnoringBatteryOptimizations(packageName)
            ) {
                result.success(true)
                return
            }
            val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
            intent.data = Uri.parse("package:$packageName")
            startActivity(intent)
            result.success(false)
        } catch (error: Exception) {
            try {
                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                result.success(false)
            } catch (inner: Exception) {
                result.error("battery_settings_failed", inner.message, null)
            }
        }
    }

    private fun requestBackgroundLocationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            val fineGranted = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
                PackageManager.PERMISSION_GRANTED
            val coarseGranted = checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) ==
                PackageManager.PERMISSION_GRANTED
            result.success(fineGranted || coarseGranted)
            return
        }
        if (
            checkSelfPermission(Manifest.permission.ACCESS_BACKGROUND_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        if (backgroundLocationPermissionReply != null) {
            result.error(
                "permission_request_in_progress",
                "A background location permission request is already in progress.",
                null
            )
            return
        }

        backgroundLocationPermissionReply = result
        requestPermissions(
            arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION),
            BACKGROUND_LOCATION_PERMISSION_REQUEST
        )
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        ensureTrackingNotificationChannel()
        if (canPostNotifications()) {
            result.success(true)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(false)
            return
        }
        if (notificationPermissionReply != null) {
            result.error(
                "permission_request_in_progress",
                "A notification permission request is already in progress.",
                null
            )
            return
        }

        notificationPermissionReply = result
        requestPermissions(
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            NOTIFICATION_PERMISSION_REQUEST
        )
    }

    private fun canPostNotifications(): Boolean {
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return false
        }
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            getSystemService(NotificationManager::class.java)
                .getNotificationChannel(TRACKING_NOTIFICATION_CHANNEL_ID)
                ?.importance == NotificationManager.IMPORTANCE_NONE
        ) {
            return false
        }
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.N ||
            getSystemService(NotificationManager::class.java).areNotificationsEnabled()
    }

    private fun ensureTrackingNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            TRACKING_NOTIFICATION_CHANNEL_ID,
            "متابعة الرحلة",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "المسافة المتبقية إلى وجهتك أثناء تشغيل المنبّه"
            lockscreenVisibility = android.app.Notification.VISIBILITY_PRIVATE
        }
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }

    private fun openNotificationSettings(result: MethodChannel.Result) {
        try {
            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(
                    Settings.EXTRA_APP_PACKAGE,
                    packageName
                )
            } else {
                Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.parse("package:$packageName")
                )
            }
            startActivity(intent)
            result.success(null)
        } catch (error: Exception) {
            result.error("notification_settings_unavailable", error.message, null)
        }
    }

    private fun canUseFullScreenIntent(): Boolean {
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE ||
            getSystemService(NotificationManager::class.java).canUseFullScreenIntent()
    }

    private fun requestFullScreenIntentAccess(result: MethodChannel.Result) {
        if (canUseFullScreenIntent()) {
            result.success(true)
            return
        }
        if (fullScreenPermissionReply != null) {
            result.error(
                "permission_request_in_progress",
                "Full-screen alarm access is already being requested.",
                null
            )
            return
        }
        fullScreenPermissionReply = result
        try {
            startActivity(
                Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT).apply {
                    data = Uri.parse("package:$packageName")
                }
            )
        } catch (error: Exception) {
            fullScreenPermissionReply = null
            result.error("full_screen_settings_unavailable", error.message, null)
        }
    }

    private fun updateTrackingNotification(title: String, text: String) {
        if (!canPostNotifications()) return
        ensureTrackingNotificationChannel()
        val arrived = text.contains("وصلت إلى نطاق التنبيه")
        val manager = getSystemService(NotificationManager::class.java)
        if (arrived) {
            ensureArrivalNotificationChannel()
            if (displayedArrivalKey == title) return
            displayedArrivalKey = title
        } else if (displayedArrivalKey != null) {
            clearArrivalNotification()
        }
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val contentIntent = launchIntent?.let {
            it.flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
            android.app.PendingIntent.getActivity(
                this,
                0,
                it,
                android.app.PendingIntent.FLAG_UPDATE_CURRENT or
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        android.app.PendingIntent.FLAG_IMMUTABLE
                    } else {
                        0
                    }
            )
        }
        val arrivalIntent = if (arrived) {
            Intent(this, ArrivalPopupActivity::class.java).apply {
                putExtra(
                    ArrivalPopupActivity.EXTRA_DESTINATION_NAME,
                    title.substringAfter("•").trim()
                )
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
        } else {
            null
        }
        val arrivalPendingIntent = arrivalIntent?.let {
            android.app.PendingIntent.getActivity(
                this,
                ARRIVAL_NOTIFICATION_ID,
                it,
                android.app.PendingIntent.FLAG_UPDATE_CURRENT or
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        android.app.PendingIntent.FLAG_IMMUTABLE
                    } else {
                        0
                    }
            )
        }
        if (arrived && isMainActivityVisible && arrivalIntent != null) {
            try {
                startActivity(arrivalIntent)
                clearArrivalNotification()
            } catch (error: Exception) {
                displayedArrivalKey = null
                android.util.Log.e("TravelAlarm", "Could not open arrival screen", error)
            }
            return
        }
        val channelId =
            if (arrived) ARRIVAL_NOTIFICATION_CHANNEL_ID else TRACKING_NOTIFICATION_CHANNEL_ID
        val builder = NotificationCompat.Builder(this, channelId)
            .setSmallIcon(android.R.drawable.ic_menu_mylocation)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setContentIntent(arrivalPendingIntent ?: contentIntent)
            .setCategory(
                if (arrived) NotificationCompat.CATEGORY_ALARM
                else NotificationCompat.CATEGORY_SERVICE
            )
            .setPriority(if (arrived) NotificationCompat.PRIORITY_HIGH else NotificationCompat.PRIORITY_LOW)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setAutoCancel(false)
        if (arrived) {
            builder.setFullScreenIntent(arrivalPendingIntent, true)
        }
        val notification = builder.build()
        manager.notify(
            if (arrived) ARRIVAL_NOTIFICATION_ID else TRACKING_NOTIFICATION_ID,
            notification
        )
    }

    private fun clearArrivalNotification() {
        displayedArrivalKey = null
        getSystemService(NotificationManager::class.java).cancel(ARRIVAL_NOTIFICATION_ID)
    }

    private fun ensureArrivalNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(ARRIVAL_NOTIFICATION_CHANNEL_ID) == null) {
            manager.createNotificationChannel(
                NotificationChannel(
                    ARRIVAL_NOTIFICATION_CHANNEL_ID,
                    "تنبيه الوصول",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "تنبيه عند الوصول إلى نطاق الوجهة"
                    lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                }
            )
        }
    }

    @Deprecated("Deprecated in Android")
    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == NOTIFICATION_PERMISSION_REQUEST) {
            val reply = notificationPermissionReply ?: return
            notificationPermissionReply = null
            reply.success(canPostNotifications())
            return
        }
        if (requestCode == BACKGROUND_LOCATION_PERMISSION_REQUEST) {
            val reply = backgroundLocationPermissionReply ?: return
            backgroundLocationPermissionReply = null
            val granted = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
                checkSelfPermission(Manifest.permission.ACCESS_BACKGROUND_LOCATION) ==
                PackageManager.PERMISSION_GRANTED
            reply.success(granted)
        }
    }

    private fun openRingtonePicker(result: MethodChannel.Result) {
        if (ringtonePickerReply != null) {
            result.error("picker_open", "The ringtone picker is already open.", null)
            return
        }

        val currentUri = getSelectedRingtoneUri()
        val defaultUri = RingtoneManager.getActualDefaultRingtoneUri(
            this,
            RingtoneManager.TYPE_RINGTONE
        ) ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
        val pickerIntent = Intent(RingtoneManager.ACTION_RINGTONE_PICKER).apply {
            putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, RingtoneManager.TYPE_RINGTONE)
            putExtra(RingtoneManager.EXTRA_RINGTONE_TITLE, "اختار نغمة المنبّه")
            putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_DEFAULT, true)
            putExtra(RingtoneManager.EXTRA_RINGTONE_DEFAULT_URI, defaultUri)
            putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, false)
            putExtra(RingtoneManager.EXTRA_RINGTONE_EXISTING_URI, currentUri ?: defaultUri)
        }

        ringtonePickerReply = result
        try {
            startActivityForResult(pickerIntent, RINGTONE_PICKER_REQUEST)
        } catch (error: Exception) {
            ringtonePickerReply = null
            result.error("picker_unavailable", error.message, null)
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != RINGTONE_PICKER_REQUEST) return

        val reply = ringtonePickerReply ?: return
        ringtonePickerReply = null
        if (resultCode != RESULT_OK) {
            reply.success(null)
            return
        }

        val selectedUri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            data?.getParcelableExtra(
                RingtoneManager.EXTRA_RINGTONE_PICKED_URI,
                Uri::class.java
            )
        } else {
            data?.getParcelableExtra(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)
        }

        getSharedPreferences(RINGTONE_PREFERENCES, MODE_PRIVATE)
            .edit()
            .putString(RINGTONE_URI_KEY, selectedUri?.toString())
            .apply()
        reply.success(getRingtoneInfo())
    }

    private fun getSelectedRingtoneUri(): Uri? {
        val storedUri = getSharedPreferences(RINGTONE_PREFERENCES, MODE_PRIVATE)
            .getString(RINGTONE_URI_KEY, null)
        return storedUri?.let(Uri::parse)
    }

    private fun getRingtoneUri(): Uri? {
        return getSelectedRingtoneUri()
            ?: RingtoneManager.getActualDefaultRingtoneUri(
                this,
                RingtoneManager.TYPE_RINGTONE
            )
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
    }

    private fun getRingtoneInfo(): Map<String, String> {
        val ringtoneUri = getRingtoneUri()
        val title = ringtoneUri?.let {
            RingtoneManager.getRingtone(this, it)?.getTitle(this)
        } ?: "نغمة رنين الهاتف الحالية"
        return buildMap {
            put("title", title)
            ringtoneUri?.let { put("uri", it.toString()) }
        }
    }

    private fun playRingtone(looping: Boolean, result: MethodChannel.Result) {
        try {
            stopRingtone()
            val ringtoneUri = getRingtoneUri()
            if (ringtoneUri == null) {
                result.error("ringtone_missing", "No ringtone is selected.", null)
                return
            }

            val ringtone = RingtoneManager.getRingtone(this, ringtoneUri)
            if (ringtone == null) {
                result.error("ringtone_unavailable", "The selected ringtone is unavailable.", null)
                return
            }

            ringtone.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                ringtone.isLooping = looping
            }
            activeRingtone = ringtone
            ringtone.play()
            result.success(null)
        } catch (error: Exception) {
            result.error("ringtone_playback_failed", error.message, null)
        }
    }

    private fun stopRingtone() {
        stopSharedRingtone()
    }
}
