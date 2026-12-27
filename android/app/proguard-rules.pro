# Neon VPN: services, the tile and the activity are kept through the manifest; keep the app package
# whole as well (small, and Flutter method-channel handlers are looked up by name only on the Dart side).
-keep class com.neonvpn.neonvpn.** { *; }
# Flutter's embedding references Play Core deferred components that the app does not ship.
-dontwarn com.google.android.play.core.**
# Tink (via security-crypto, used by SecureStore) references error-prone annotations at compile
# time only; they are not needed at runtime.
-dontwarn com.google.errorprone.annotations.**
-dontwarn javax.annotation.**
