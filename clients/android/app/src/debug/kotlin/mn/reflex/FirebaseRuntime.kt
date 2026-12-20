package mn.reflex

import android.content.Context
import coil.Coil
import coil.ImageLoader
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.FirebaseFirestoreSettings
import com.google.firebase.functions.FirebaseFunctions
import com.google.firebase.storage.FirebaseStorage
import mn.reflex.core.network.BuildConfig
import mn.reflex.core.network.NetworkModule
import mn.reflex.core.network.QaEnvironment

internal object FirebaseRuntime {
    fun initialize(context: Context) {
        if (!QaEnvironment.enabled) return
        check(FirebaseApp.getApps(context).isEmpty()) { "QA must initialize Firebase before any other client" }
        val app = FirebaseApp.initializeApp(context, FirebaseOptions.Builder()
            .setProjectId(QaEnvironment.projectId)
            .setApplicationId("1:1234567890:android:0000000000000000000000")
            .setApiKey("fake-api-key")
            .setGcmSenderId("1234567890")
            .setStorageBucket("${QaEnvironment.projectId}.appspot.com")
            .build())
        app.setDataCollectionDefaultEnabled(false)
        FirebaseAuth.getInstance(app).useEmulator(QaEnvironment.host, BuildConfig.QA_AUTH_PORT)
        FirebaseFirestore.getInstance(app).apply {
            useEmulator(QaEnvironment.host, BuildConfig.QA_FIRESTORE_PORT)
            firestoreSettings = FirebaseFirestoreSettings.Builder(firestoreSettings)
                .setPersistenceEnabled(false).build()
        }
        FirebaseFunctions.getInstance(app, "asia-east2")
            .useEmulator(QaEnvironment.host, BuildConfig.QA_FUNCTIONS_PORT)
        FirebaseStorage.getInstance(app).useEmulator(QaEnvironment.host, BuildConfig.QA_STORAGE_PORT)
        Coil.setImageLoader(ImageLoader.Builder(context).okHttpClient(NetworkModule.provideOkHttpClient().newBuilder().apply {
            // Both native apps share fixture URLs; Android reaches host loopback through 10.0.2.2.
            interceptors().add(0, okhttp3.Interceptor { chain ->
                val url = chain.request().url
                val localUrl = if (url.host == "127.0.0.1" || url.host == "localhost")
                    url.newBuilder().host(QaEnvironment.host).build() else url
                chain.proceed(chain.request().newBuilder().url(localUrl).build())
            })
        }.build()).build())
    }
}
