import Foundation
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore
import FirebaseMessaging

public enum FirebaseConfig {
    /// Check if Firebase is configured
    public static var isConfigured: Bool {
        configuredApp != nil
    }

    private static let configureLock = NSLock()
    private static var configuredApp: FirebaseApp? {
        #if DEBUG
        if QARuntime.isEmulatorEnabled { return FirebaseApp.app(name: "reflex-qa") }
        #endif
        return FirebaseApp.app()
    }

    /// Configure Firebase on first use without making normal Home launch wait.
    /// FirebaseApp.configure() is documented thread safe; the lock keeps two
    /// first-callers from racing the isConfigured check. In practice this runs
    /// on the main thread during launch — off-main is a rare late-caller path.
    public static func configureIfNeeded() {
        if !QARuntime.isEmulatorEnabled, isConfigured { return }
        configureLock.lock()
        defer { configureLock.unlock() }
        guard configuredApp == nil else { return }
        #if DEBUG
        if let configuration = QARuntime.configuration {
            AppCheckBootstrap.configure()
            let options = FirebaseOptions(googleAppID: "1:1234567890:ios:0000000000000000000000", gcmSenderID: "1234567890")
            options.projectID = configuration.projectId
            options.apiKey = "A" + String(repeating: "0", count: 38)
            FirebaseApp.configure(name: "reflex-qa", options: options)
            let app = FirebaseApp.app(name: "reflex-qa")!
            app.isDataCollectionDefaultEnabled = false
            let authHost = configuration.host == "[::1]" ? "::1" : configuration.host
            Auth.auth(app: app).useEmulator(withHost: authHost, port: configuration.authPort)
            // Simulators cannot do silent APNs verification; without this the SDK opens
            // reCAPTCHA, which needs a live Firebase project. The emulator accepts any number.
            Auth.auth(app: app).settings?.isAppVerificationDisabledForTesting = true
            let database = Firestore.firestore(app: app)
            let settings = database.settings
            let host = configuration.host == "::1" ? "[::1]" : configuration.host
            settings.host = "\(host):\(configuration.firestorePort)"
            settings.isSSLEnabled = false
            settings.cacheSettings = MemoryCacheSettings()
            database.settings = settings
            return
        }
        if QARuntime.isUnitTesting { return }
        #endif
        AppCheckBootstrap.configure()
        FirebaseApp.configure()
    }

    /// Firestore database instance
    public static var db: Firestore {
        configureIfNeeded()
        guard let app = configuredApp else { preconditionFailure("Firebase is disabled in the unit test host") }
        return Firestore.firestore(app: app)
    }

    /// Firebase Auth instance
    public static var auth: Auth {
        configureIfNeeded()
        guard let app = configuredApp else { preconditionFailure("Firebase is disabled in the unit test host") }
        return Auth.auth(app: app)
    }

    /// Firebase Messaging instance
    public static var messaging: Messaging {
        precondition(!QARuntime.suppressesExternalServices, "Messaging is disabled in QA")
        configureIfNeeded()
        return Messaging.messaging()
    }

    /// Current authenticated user ID
    public static var currentUserId: String? {
        if QARuntime.isUnitTesting && !QARuntime.isEmulatorEnabled { return nil }
        return auth.currentUser?.uid
    }

    /// Check if user is authenticated
    public static var isAuthenticated: Bool {
        currentUserId != nil
    }

    /// APNs environment for release vs debug builds (`.unknown` can mis-route App Store tokens).
    public static var messagingAPNSTokenType: MessagingAPNSTokenType {
        #if DEBUG
        return .sandbox
        #else
        return .prod
        #endif
    }

    #if os(iOS)
    public static func setAuthAPNSToken(_ token: Data) {
        guard !QARuntime.suppressesExternalServices else { return }
        #if DEBUG
        auth.setAPNSToken(token, type: .sandbox)
        #else
        auth.setAPNSToken(token, type: .prod)
        #endif
    }
    #endif
}

// MARK: - Firestore Collection References

public extension FirebaseConfig {
    static var usersCollection: CollectionReference {
        db.collection("users")
    }

    static var productsCollection: CollectionReference {
        db.collection("products")
    }

    static var categoriesCollection: CollectionReference {
        db.collection("categories")
    }

    static var ordersCollection: CollectionReference {
        db.collection("orders")
    }

    static var campaignsCollection: CollectionReference {
        db.collection("campaigns")
    }

    static var homeSettingsCollection: CollectionReference {
        db.collection("homeSettings")
    }

    static var deviceTokensCollection: CollectionReference {
        db.collection("deviceTokens")
    }

    static var notificationPreferencesCollection: CollectionReference {
        db.collection("notificationPreferences")
    }

    static var notificationsCollection: CollectionReference {
        db.collection("notifications")
    }
}
