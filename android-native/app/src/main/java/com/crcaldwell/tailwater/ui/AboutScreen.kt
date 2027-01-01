package com.crcaldwell.tailwater.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AboutScreen(onBack: () -> Unit) {
    Column(Modifier.fillMaxSize()) {
        TopAppBar(title = { Text("About") }, navigationIcon = { IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") } })
        Column(Modifier.verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text("Arkansas Tailwaters", style = MaterialTheme.typography.headlineSmall)
            Text("Generation schedules and forecasts, lake levels, maps, regulations and flies for Arkansas trout tailwaters.")
            Text("Schedules come from the Southwestern Power Administration. Dam readings come from the U.S. Army Corps of Engineers, and weather from the National Weather Service. \"Likely\" generation is our own forecast, not an official schedule: once SWPA posts a schedule, trust it over the forecast.")
            Text("Water can rise quickly below a dam at any time. Always watch the water.", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.tertiary)
            Text("arkansastailwaters.com", color = MaterialTheme.colorScheme.primary)
        }
    }
}
