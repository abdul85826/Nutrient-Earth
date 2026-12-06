# Flutter & Android R8/ProGuard rules for Nutrient Earth release builds
-keepattributes *Annotation*
-keepattributes Signature,InnerClasses,EnclosingMethod

# Keep Flutter embedding & platform plugin channels
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Keep AndroidX Health Connect & Google Play Services Sign-In
-keep class androidx.health.connect.client.** { *; }
-keep class com.google.android.gms.auth.** { *; }

# Keep WebView JS bridge annotations (Turnstile / Stitch screens)
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}

# Flutter embedding optional deferred Play Core references (unused when deferred components are absent)
-dontwarn com.google.android.play.core.**

