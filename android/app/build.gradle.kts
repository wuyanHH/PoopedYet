import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 读取本机正式签名配置（android/key.properties 已被 .gitignore 忽略，绝不入库）。
// 若本机或 CI 未提供密钥配置，则自动回退到 debug 签名以保持构建可用。
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
val hasReleaseKeystore = if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
    val storeFileProp = keystoreProperties.getProperty("storeFile")
    val resolvedStoreFile = if (!storeFileProp.isNullOrBlank()) rootProject.file(storeFileProp) else null
    resolvedStoreFile != null && resolvedStoreFile.exists()
} else {
    false
}
if (!hasReleaseKeystore) {
    logger.lifecycle("PoopedYet: 未检测到 android/key.properties 或对应密钥库文件，release 构建将自动回退使用 debug 签名。")
}

android {
    namespace = "com.poopedyet.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.poopedyet.app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            // 有正式密钥库时使用正式签名；无密钥库时回退 debug 签名
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            // 开启 R8 代码混淆/压缩与未使用资源裁剪（动态资源见 res/raw/keep.xml）
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    // 仅 JVM 单元测试使用，不进入 APK 产物
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
}

// 构建瘦身：lucide_icons_flutter 内置了 6 套未使用的可变字重字体（合计约 1.34 MB），
// 全项目仅使用经 tree-shake 的 lucide.ttf，因此在资产拷贝/合并阶段精准清理，零功能影响。
tasks.configureEach {
    if (name.startsWith("copyFlutterAssets") || (name.startsWith("merge") && name.endsWith("Assets"))) {
        doLast {
            outputs.files.forEach { dir ->
                if (dir.isDirectory) {
                    dir.walkTopDown()
                        .filter {
                            it.isFile &&
                                it.name.startsWith("LucideVariable-w") &&
                                it.name.endsWith(".ttf")
                        }
                        .forEach { it.delete() }
                }
            }
        }
    }
}
