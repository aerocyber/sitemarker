# Keep MainActivity and JNI/JNIgen bridge classes
-keep class io.github.aerocyber.sitemarker.MainActivity { *; }
-keep class com.github.dart_lang.jni.** { *; }

# Keep Flutter embedding and plugin entrypoints
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Suppresses R8 errors for optional Play Core classes referenced by Flutter's embedding
-dontwarn com.google.android.play.core.**