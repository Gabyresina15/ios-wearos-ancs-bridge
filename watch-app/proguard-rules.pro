-keep class com.ancsbridge.watch.ble.** { *; }
-keep class com.ancsbridge.watch.health.** { *; }
-keep class com.ancsbridge.watch.hfp.** { *; }
-keep class com.ancsbridge.watch.pan.** { *; }
-keep class com.ancsbridge.watch.tile.** { *; }
-keep class com.ancsbridge.watch.ui.MainActivity { public <init>(); }

-keep class androidx.health.connect.** { *; }
-dontwarn com.google.common.**
-dontwarn javax.annotation.**
