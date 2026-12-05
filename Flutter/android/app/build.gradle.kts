import java.util.Properties
import java.awt.Color
import java.awt.RenderingHints
import java.awt.image.BufferedImage
import javax.imageio.ImageIO

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// El propietario conserva su clave privada. Sin configuración se sigue
// compilando la edición de pruebas; nunca se finge una firma comercial.
val signingFile = rootProject.file("key.properties")
val signingProps = Properties()
if (signingFile.exists()) {
    signingFile.inputStream().use { signingProps.load(it) }
    require(listOf("storeFile","storePassword","keyAlias","keyPassword").all {
        !signingProps.getProperty(it).isNullOrBlank()
    }) { "key.properties incompleto" }
}

android {
    namespace = "com.example.dorada_motors"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.doradamotors.local"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (signingFile.exists()) {
            create("comercial") {
                storeFile = rootProject.file(signingProps.getProperty("storeFile"))
                storePassword = signingProps.getProperty("storePassword")
                keyAlias = signingProps.getProperty("keyAlias")
                keyPassword = signingProps.getProperty("keyPassword")
            }
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(
                if (signingFile.exists()) "comercial" else "debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}


// Generate the Android launcher icon from the existing official company logo
// on every build, including local builds. No extra package or online image.
val companyLogo = file("../../assets/imagenes/logo_adn_imports.png")
val companyIconResources = layout.buildDirectory.dir("generated/companyLauncher/res")
val generateCompanyLauncherIcon by tasks.registering {
    inputs.file(companyLogo)
    outputs.dir(companyIconResources)
    doLast {
        val logo = ImageIO.read(companyLogo) ?: error("No se pudo leer el logotipo de ADN Imports")
        // Keep the eagle and official ADN lettering; omit only the small slogan
        // so the mark stays legible at launcher size.
        val emblem = logo.getSubimage(0, 0, logo.width, (logo.height * 0.83).toInt())
        val root = companyIconResources.get().asFile
        val densities = listOf("mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi")
        val legacySizes = listOf(48, 72, 96, 144, 192)
        val adaptiveSizes = listOf(108, 162, 216, 324, 432)
        fun drawIcon(size: Int, adaptive: Boolean): BufferedImage {
            val out = BufferedImage(size, size, BufferedImage.TYPE_INT_ARGB)
            val g = out.createGraphics()
            try {
                g.setRenderingHint(RenderingHints.KEY_INTERPOLATION, RenderingHints.VALUE_INTERPOLATION_BICUBIC)
                if (!adaptive) {
                    g.color = Color(0x28, 0x06, 0x00)
                    g.fillRect(0, 0, size, size)
                }
                val available = size * (if (adaptive) 0.60 else 0.94)
                val scale = minOf(available / emblem.width, available / emblem.height)
                val w = (emblem.width * scale).toInt()
                val h = (emblem.height * scale).toInt()
                g.drawImage(emblem, (size - w) / 2, (size - h) / 2, w, h, null)
            } finally {
                g.dispose()
            }
            return out
        }
        densities.forEachIndexed { index, density ->
            val mipmap = root.resolve("mipmap-$density").apply { mkdirs() }
            ImageIO.write(drawIcon(legacySizes[index], false), "png", mipmap.resolve("ic_dorada_company.png"))
            ImageIO.write(drawIcon(adaptiveSizes[index], true), "png", mipmap.resolve("ic_dorada_company_foreground.png"))
        }
        val values = root.resolve("values").apply { mkdirs() }
        values.resolve("dorada_icon_colors.xml").writeText(
            """<resources><color name="dorada_icon_background">#280600</color></resources>"""
        )
        val adaptive = root.resolve("mipmap-anydpi-v26").apply { mkdirs() }
        adaptive.resolve("ic_dorada_company.xml").writeText(
            """<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
                <background android:drawable="@color/dorada_icon_background"/>
                <foreground android:drawable="@mipmap/ic_dorada_company_foreground"/>
            </adaptive-icon>""".trimIndent()
        )
    }
}
android.sourceSets.getByName("main").res.srcDir(companyIconResources.get().asFile)
tasks.named("preBuild").configure { dependsOn(generateCompanyLauncherIcon) }
