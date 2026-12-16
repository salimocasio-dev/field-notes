# Capacitor finds plugins and their methods by reflection; R8 must not remove or rename them.
-keep @com.getcapacitor.annotation.CapacitorPlugin class dev.salimocasio.coqui.platform.** {
    @com.getcapacitor.PluginMethod <methods>;
    @com.getcapacitor.annotation.ActivityCallback <methods>;
    @com.getcapacitor.annotation.PermissionCallback <methods>;
}
-keep class dev.salimocasio.coqui.platform.** { *; }
