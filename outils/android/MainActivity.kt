package fr.listecourses.liste_de_courses

import android.Manifest
import android.content.ComponentName
import android.content.ContentUris
import android.content.ContentValues
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

// Ticket de caisse reçu d'une autre application : « Partager » (ACTION_SEND) ou « Ouvrir avec » (ACTION_VIEW)
// d'un PDF. Le fichier est copié dans le cache de l'application, puis son chemin est remis à Flutter
// (canal « fr.listecourses/ticket ») : « ticketRecu » au démarrage, « ticket » si l'application était déjà ouverte.
// Copié dans le projet Android par outils/preparer.py.
class MainActivity : FlutterActivity() {
    private var canal: MethodChannel? = null
    private var enAttente: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        canal = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fr.listecourses/ticket").also {
            it.setMethodCallHandler { appel, resultat ->
                if (appel.method == "ticketRecu") {
                    resultat.success(enAttente)
                    enAttente = null
                } else if (appel.method == "peutInstaller") {
                    // 18/11/2026 : l'autorisation est demandée avant le téléchargement, pas après.
                    if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                        startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                        resultat.success(false)
                    } else {
                        resultat.success(true)
                    }
                } else if (appel.method == "installerApk") {
                    resultat.success(installerApk(appel.arguments as String))
                } else if (appel.method == "ouvrirPdf") {
                    resultat.success(ouvrirPdf(appel.arguments as String))
                } else if (appel.method == "copieDocuments") {
                    resultat.success(copieDocuments(appel.argument<String>("nom")!!, appel.argument<String>("chemin")!!))
                } else if (appel.method == "effacerDocument") {
                    resultat.success(effacerDocument(appel.argument<String>("nom")!!))
                } else if (appel.method == "partagerFichier") {
                    resultat.success(partagerFichier(appel.argument<String>("chemin")!!, appel.argument<String>("titre") ?: ""))
                } else {
                    resultat.notImplemented()
                }
            }
        }
        enAttente = copier(intent)
        // Notifications du foyer par Firebase (NotificationsEmplettes.kt) : abonnement au canal du membre.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fr.listecourses/notifications").setMethodCallHandler { appel, resultat ->
            try {
                when (appel.method) {
                    // Firebase configuré dans cette version (secret GitHub GOOGLE_SERVICES_JSON) ?
                    "disponible" -> resultat.success(FirebaseApp.getApps(this).isNotEmpty())
                    "autorisees" -> resultat.success(autorisees())
                    "autoriser" -> {
                        if (Build.VERSION.SDK_INT >= 33 && !autorisees()) {
                            ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7)
                        }
                        resultat.success(autorisees())
                    }
                    "abonner" -> FirebaseMessaging.getInstance().subscribeToTopic(appel.arguments as String)
                        .addOnCompleteListener { resultat.success(it.isSuccessful) }
                    "desabonner" -> FirebaseMessaging.getInstance().unsubscribeFromTopic(appel.arguments as String)
                        .addOnCompleteListener { resultat.success(it.isSuccessful) }
                    "essai" -> {
                        NotificationsEmplettes.afficher(this, "Emplettes", appel.arguments as String, 1)
                        resultat.success(true)
                    }
                    else -> resultat.notImplemented()
                }
            } catch (e: Exception) {
                resultat.error("notifications", e.message, null)
            }
        }
    }

    private fun autorisees(): Boolean = Build.VERSION.SDK_INT < 33 ||
        ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == ACTION_INSTALLATION) return suiteInstallation(intent)
        setIntent(intent)
        val chemin = copier(intent) ?: return
        val c = canal
        if (c == null) enAttente = chemin else c.invokeMethod("ticket", chemin)
    }

    // Mise à jour (18/11/2026) : l'APK téléchargée dans les fichiers de l'application est confiée à l'installateur
    // d'Android, qui demande confirmation. La première fois, Android demande d'autoriser Emplettes à installer
    // des applications : on ouvre ce réglage, puis l'utilisateur relance la mise à jour.
    private fun installerApk(chemin: String): String {
        return try {
            if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                return "autorisation"
            }
            // 22/12/2026 (Aristide : « la mise à jour ne marche pas car l'application est active ») : installation
            // par une session de PackageInstaller (et non plus en confiant le fichier à une autre application) :
            // Android remplace l'application en cours et la ferme lui-même au moment de l'installation.
            val installateur = packageManager.packageInstaller
            val parametres = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
            parametres.setAppPackageName(packageName)
            if (Build.VERSION.SDK_INT >= 31) {
                parametres.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
            }
            val numero = installateur.createSession(parametres)
            installateur.openSession(numero).use { session ->
                val fichier = File(chemin)
                session.openWrite("emplettes.apk", 0, fichier.length()).use { sortie ->
                    fichier.inputStream().use { it.copyTo(sortie) }
                    session.fsync(sortie)
                }
                val retour = Intent(this, MainActivity::class.java).setAction(ACTION_INSTALLATION)
                val drapeaux = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
                session.commit(PendingIntent.getActivity(this, numero, retour, drapeaux).intentSender)
            }
            "ok"
        } catch (e: Exception) {
            "erreur : ${e.message}"
        }
    }

    // Réponse de PackageInstaller : confirmation à demander à l'utilisateur, ou échec à signaler.
    private fun suiteInstallation(intent: Intent) {
        val etat = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        if (etat == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            @Suppress("DEPRECATION")
            val confirmer = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT) ?: return
            startActivity(confirmer.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } else if (etat != PackageInstaller.STATUS_SUCCESS) {
            val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE) ?: "code $etat"
            android.widget.Toast.makeText(this, "Mise à jour non installée : $message", android.widget.Toast.LENGTH_LONG).show()
        }
    }

    companion object {
        private const val ACTION_INSTALLATION = "fr.listecourses.INSTALLATION"
    }

    // Ticket rangé dans les fichiers de l'application : prêté au lecteur de PDF (FileProvider
    // « <application>.tickets », déclaré par outils/preparer.py).
    private fun ouvrirPdf(chemin: String): Boolean {
        return try {
            val uri = FileProvider.getUriForFile(this, "$packageName.tickets", File(chemin))
            val voir = Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/pdf")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            // L'application elle-même sait recevoir un PDF : on l'écarte, pour ne proposer que les lecteurs.
            val choix = Intent.createChooser(voir, "Ouvrir le ticket").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            if (Build.VERSION.SDK_INT >= 24) {
                choix.putExtra(Intent.EXTRA_EXCLUDE_COMPONENTS, arrayOf(ComponentName(this, MainActivity::class.java)))
            }
            startActivity(choix)
            true
        } catch (e: Exception) {
            false
        }
    }

    // Sauvegardes (03/11/2026) : chaque copie est aussi déposée dans Documents/Emplettes du téléphone
    // (MediaStore, Android 10 et suivants, sans autorisation) ; elle y reste après une désinstallation.
    private val dossierDocuments = "Documents/Emplettes/"

    private fun trouverDocument(nom: String): Uri? {
        if (Build.VERSION.SDK_INT < 29) return null
        val table = MediaStore.Files.getContentUri("external")
        contentResolver.query(
            table, arrayOf(MediaStore.MediaColumns._ID),
            "${MediaStore.MediaColumns.RELATIVE_PATH} = ? AND ${MediaStore.MediaColumns.DISPLAY_NAME} = ?",
            arrayOf(dossierDocuments, nom), null
        )?.use { c -> if (c.moveToFirst()) return ContentUris.withAppendedId(table, c.getLong(0)) }
        return null
    }

    private fun copieDocuments(nom: String, chemin: String): Boolean {
        if (Build.VERSION.SDK_INT < 29) return false
        return try {
            val uri = trouverDocument(nom) ?: contentResolver.insert(
                MediaStore.Files.getContentUri("external"),
                ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, nom)
                    put(MediaStore.MediaColumns.MIME_TYPE, "application/octet-stream")
                    put(MediaStore.MediaColumns.RELATIVE_PATH, dossierDocuments)
                }
            ) ?: return false
            contentResolver.openOutputStream(uri, "wt")?.use { sortie -> File(chemin).inputStream().use { it.copyTo(sortie) } }
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun effacerDocument(nom: String): Boolean {
        return try {
            val uri = trouverDocument(nom) ?: return false
            contentResolver.delete(uri, null, null) > 0
        } catch (e: Exception) {
            false
        }
    }

    // « Sauvegarder maintenant » : le fichier est proposé aux autres applications (Drive, mail, Fichiers…).
    private fun partagerFichier(chemin: String, titre: String): Boolean {
        return try {
            val uri = FileProvider.getUriForFile(this, "$packageName.tickets", File(chemin))
            val envoi = Intent(Intent.ACTION_SEND).setType("application/octet-stream")
                .putExtra(Intent.EXTRA_STREAM, uri)
                .putExtra(Intent.EXTRA_SUBJECT, titre)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            val choix = Intent.createChooser(envoi, titre).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            if (Build.VERSION.SDK_INT >= 24) {
                choix.putExtra(Intent.EXTRA_EXCLUDE_COMPONENTS, arrayOf(ComponentName(this, MainActivity::class.java)))
            }
            startActivity(choix)
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun copier(intent: Intent?): String? {
        if (intent == null) return null
        val uri: Uri = when (intent.action) {
            Intent.ACTION_SEND ->
                if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                else @Suppress("DEPRECATION") intent.getParcelableExtra(Intent.EXTRA_STREAM)
            Intent.ACTION_VIEW -> intent.data
            else -> null
        } ?: return null
        // Une seule lecture par réception (pas de nouvelle copie au retour dans l'application).
        intent.action = Intent.ACTION_MAIN
        return try {
            val f = File(cacheDir, "ticket-recu-${System.currentTimeMillis()}.pdf")
            contentResolver.openInputStream(uri)?.use { entree -> f.outputStream().use { entree.copyTo(it) } } ?: return null
            f.absolutePath
        } catch (e: Exception) {
            null
        }
    }
}
