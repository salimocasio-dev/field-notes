# Capacitor finds plugins and their methods by name and reflection (capacitor.plugins.json), so
# R8 must neither remove nor rename them.
-keepattributes *Annotation*
-keep @com.getcapacitor.annotation.CapacitorPlugin class * {
    public <init>();
    @com.getcapacitor.PluginMethod <methods>;
    @com.getcapacitor.annotation.ActivityCallback <methods>;
    @com.getcapacitor.annotation.PermissionCallback <methods>;
}
-keep class * extends com.getcapacitor.Plugin { *; }
# The eight plugins of @coqui/platform and what they use.
-keep class dev.salimocasio.coqui.platform.** { *; }
