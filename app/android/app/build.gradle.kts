import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.chatmelier.chatmelier"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.chatmelier.chatmelier"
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
        multiDexEnabled = true

        // Notifications push (lot N) : la configuration PUBLIQUE de Firebase, en ressources lues
        // par le SDK natif au démarrage du processus (un push qui réveille l'app fermée), sans
        // google-services.json dans ce dépôt public. Les valeurs viennent de l'environnement
        // du build (build_bundle.sh lit ~/.chatmelier/firebase.env) ; absentes : pas de push.
        listOf(
            "google_app_id" to "FIREBASE_ANDROID_APP_ID",
            "gcm_defaultSenderId" to "FIREBASE_SENDER_ID",
            "google_api_key" to "FIREBASE_ANDROID_API_KEY",
            "project_id" to "FIREBASE_PROJECT_ID",
            "google_storage_bucket" to "FIREBASE_STORAGE_BUCKET",
        ).forEach { (ressource, variable) ->
            val valeur = System.getenv(variable)
            if (!valeur.isNullOrBlank()) resValue("string", ressource, valeur)
        }
    }

    buildFeatures {
        resValues = true
    }

    androidResources {
        noCompress += "tflite"
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = keystoreProperties["storeFile"]?.let { file(it as String) }
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }

    buildTypes {
        release {
            // Sans key.properties, pas de version publiable : elle retombait en silence sur la clé de
            // développement, et le Play Store refusait l'AAB (ou pire, l'APK s'installait sous une
            // autre signature). L'erreur n'arrive qu'au moment de construire une release.
            signingConfig = signingConfigs.findByName("release")?.takeIf { keystorePropertiesFile.exists() }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    implementation("com.google.mlkit:text-recognition:16.0.1")
    implementation("com.google.ai.edge.litert:litert:1.4.2")
    // La pose courte de la Loupe (PoseCourte.kt) : la même version que l'extension camera_android_camerax.
    implementation("androidx.camera:camera-core:1.6.1")
    implementation("androidx.camera:camera-camera2:1.6.1")
    implementation("androidx.camera:camera-lifecycle:1.6.1")
    implementation("com.google.guava:guava:33.5.0-android")
}

gradle.taskGraph.whenReady {
    val publie = allTasks.any { it.project == project && it.name.matches(Regex("(assemble|bundle|package)Release")) }
    if (publie && !keystorePropertiesFile.exists()) {
        throw GradleException("android/key.properties manque : une version « release » ne se construit pas sans la clé de publication (setup_playstore_keystore.sh).")
    }
}
