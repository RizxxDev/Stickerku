# Keep Go / gomobile JNI bridge (wa_bridge.aar)
-keep class go.** { *; }
-keep class wabridge.** { *; }

# Keep StikerKu Android components & MethodChannel helpers
-keep class com.stikerku.stikerku.** { *; }

# Keep Google ML Kit Selfie Segmentation & Play Services JNI/reflection
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.mlkit.**
-dontwarn com.google.android.gms.**
-dontwarn com.google.android.play.core.**
-dontwarn io.flutter.embedding.**
