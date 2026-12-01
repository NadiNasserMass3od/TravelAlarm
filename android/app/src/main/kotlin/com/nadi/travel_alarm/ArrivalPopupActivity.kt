package com.nadi.travel_alarm

import android.app.Activity
import android.app.NotificationManager
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.os.Vibrator
import android.view.Gravity
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel

class ArrivalPopupActivity : Activity() {
    companion object {
        const val EXTRA_DESTINATION_NAME = "destination_name"
        private const val RINGTONE_CHANNEL = "com.nadi.travel_alarm/ringtone"
        private const val ARRIVAL_NOTIFICATION_ID = 75416
        private val MIDNIGHT = Color.rgb(23, 20, 40)
        private val MINT = Color.rgb(84, 224, 178)
        private val OFF_WHITE = Color.rgb(247, 242, 255)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        showAboveLockScreen()
        getSystemService(NotificationManager::class.java).cancel(ARRIVAL_NOTIFICATION_ID)
        setContentView(createPopup())
    }

    @Suppress("DEPRECATION")
    override fun onBackPressed() = Unit

    private fun showAboveLockScreen() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            )
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        window.statusBarColor = MIDNIGHT
        window.navigationBarColor = MIDNIGHT
    }

    private fun createPopup(): LinearLayout {
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(28), dp(32), dp(28), dp(32))
            background = GradientDrawable().apply {
                setColor(MIDNIGHT)
                cornerRadius = dp(30).toFloat()
            }
        }

        val alarmIcon = TextView(this).apply {
            text = "⏰"
            textSize = 58f
            gravity = Gravity.CENTER
        }
        val heading = TextView(this).apply {
            text = "وصلت لوجهتك"
            textSize = 30f
            setTextColor(OFF_WHITE)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            textDirection = TextView.TEXT_DIRECTION_RTL
            setPadding(0, dp(18), 0, dp(8))
        }
        val destination = intent.getStringExtra(EXTRA_DESTINATION_NAME).orEmpty()
        val detail = TextView(this).apply {
            text = if (destination.isBlank()) "حان وقت الاستيقاظ" else destination
            textSize = 20f
            setTextColor(MINT)
            gravity = Gravity.CENTER
            textDirection = TextView.TEXT_DIRECTION_RTL
            setPadding(0, 0, 0, dp(30))
        }
        val stopButton = Button(this).apply {
            text = "إيقاف المنبّه"
            textSize = 20f
            setTextColor(MIDNIGHT)
            isAllCaps = false
            typeface = Typeface.DEFAULT_BOLD
            background = GradientDrawable().apply {
                setColor(MINT)
                cornerRadius = dp(20).toFloat()
            }
            setOnClickListener { stopAlarmAndClose() }
        }
        val buttonLayout = LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            dp(64)
        )

        container.addView(alarmIcon)
        container.addView(heading)
        container.addView(detail)
        container.addView(stopButton, buttonLayout)
        return container
    }

    private fun stopAlarmAndClose() {
        MainActivity.stopSharedRingtone()
        getSystemService(Vibrator::class.java)?.cancel()
        getSystemService(NotificationManager::class.java).cancel(ARRIVAL_NOTIFICATION_ID)
        val engine = FlutterEngineCache.getInstance().get(TravelAlarmApplication.ENGINE_ID)
        if (engine != null) {
            MethodChannel(engine.dartExecutor.binaryMessenger, RINGTONE_CHANNEL)
                .invokeMethod("stopAlarmFromNotification", null)
        }
        finish()
    }

    private fun dp(value: Int): Int =
        (value * resources.displayMetrics.density).toInt()
}
