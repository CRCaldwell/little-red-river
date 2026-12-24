package com.crcaldwell.tailwater

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject

/** Counts the parts of a file and writes the number into it, as backend/seal.py does before publishing. */
fun seal(f: JsonObject): JsonObject {
    fun size(e: JsonElement): Int = when (e) { is JsonObject -> (e - "parts").values.sumOf { 1 + size(it) }; is JsonArray -> e.sumOf { 1 + size(it) }; else -> 0 }
    fun one(o: JsonObject) = JsonObject(o + ("parts" to JsonPrimitive(size(o))))
    val rules = f["regulations"] as? JsonObject
    return one(if (rules == null) f else JsonObject(f + ("regulations" to one(rules))))
}
fun seal(text: String) = seal(Json.parseToJsonElement(text).jsonObject).toString()
