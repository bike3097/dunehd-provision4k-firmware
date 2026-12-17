# 保留 JSON-RPC 数据模型字段，避免 R8 裁剪后影响调试/序列化定位
-keep class com.dunehd.remote.data.model.** { *; }
-dontwarn org.jetbrains.annotations.**

# OkHttp / Conscrypt 等可选依赖未引入时避免 R8 缺失类告警
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**

# Log4j2（2.26.x，Android 兼容）：配置插件通过反射加载，保留核心类与注解元数据
-keep class org.apache.logging.log4j.** { *; }
-keepattributes *Annotation*, Signature, InnerClasses, EnclosingMethod
-dontwarn org.apache.logging.log4j.**
-dontwarn javax.naming.**
-dontwarn javax.script.**
-dontwarn javax.annotation.processing.**
-dontwarn java.lang.management.**
