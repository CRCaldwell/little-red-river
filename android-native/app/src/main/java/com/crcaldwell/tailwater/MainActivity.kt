package com.crcaldwell.tailwater

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.ui.Modifier
import com.crcaldwell.tailwater.data.FeedRepository
import com.crcaldwell.tailwater.ui.App
import com.crcaldwell.tailwater.ui.theme.TailwatersTheme

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val repo = FeedRepository.get(this)
        setContent {
            TailwatersTheme {
              androidx.compose.runtime.CompositionLocalProvider(com.crcaldwell.tailwater.ui.LocalRepo provides repo) {
                Scaffold(containerColor = MaterialTheme.colorScheme.surface) { pad ->
                    App(repo, Modifier.fillMaxSize().padding(pad))
                }
              }
            }
        }
    }
}
