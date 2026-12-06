package com.miao.cloudmusic

import android.Manifest
import android.graphics.Color
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import com.miao.cloudmusic.data.Library
import com.miao.cloudmusic.playback.Player
import com.miao.cloudmusic.ui.App

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(navigationBarStyle = SystemBarStyle.auto(Color.TRANSPARENT, Color.TRANSPARENT))
        Library.attach(this)
        Player.attach(this)
        // The media notification with playback controls needs this permission on Android 13 and later.
        registerForActivityResult(ActivityResultContracts.RequestPermission()) {}
            .launch(Manifest.permission.POST_NOTIFICATIONS)
        setContent { App() }
    }

    override fun onDestroy() {
        if (isFinishing) Player.detach()
        super.onDestroy()
    }
}
