package com.crcaldwell.tailwater.data

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Small helpers for the curated text files (fishing, regulations, research, local info), read as plain JSON. */
fun JsonElement?.obj(): JsonObject? = this as? JsonObject
fun JsonElement?.arr(): List<JsonElement> = (this as? JsonArray) ?: emptyList()
fun JsonObject?.s(key: String): String? = (this?.get(key) as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content?.takeIf { it.isNotBlank() }
fun JsonObject?.d(key: String): Double? = (this?.get(key) as? JsonPrimitive)?.content?.toDoubleOrNull()
fun JsonObject?.b(key: String): Boolean = (this?.get(key) as? JsonPrimitive)?.content == "true"
fun JsonObject?.o(key: String): JsonObject? = this?.get(key) as? JsonObject
fun JsonObject?.a(key: String): List<JsonElement> = this?.get(key).arr()
fun JsonObject?.strings(key: String): List<String> = a(key).mapNotNull { (it as? JsonPrimitive)?.content }
fun JsonObject?.ints(key: String): List<Int> = a(key).mapNotNull { (it as? JsonPrimitive)?.content?.toDoubleOrNull()?.toInt() }
fun List<JsonElement>.objs(): List<JsonObject> = mapNotNull { it as? JsonObject }
