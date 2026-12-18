# kotlinx.serialization keeps its generated serializers via its own consumer rules.
-keepattributes *Annotation*, InnerClasses
# Belt and braces for the feed models (decoded by kotlinx.serialization).
-keep,includedescriptorclasses class com.crcaldwell.tailwater.data.**$$serializer { *; }
-keepclassmembers class com.crcaldwell.tailwater.data.** { *** Companion; }
-keepclasseswithmembers class com.crcaldwell.tailwater.data.** { kotlinx.serialization.KSerializer serializer(...); }
