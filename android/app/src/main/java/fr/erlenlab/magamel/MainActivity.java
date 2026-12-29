package fr.erlenlab.magamel;

import android.Manifest;
import android.app.Activity;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.ContentValues;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Insets;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.MediaStore;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.GeolocationPermissions;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;

import java.io.ByteArrayInputStream;
import java.io.IOException;

/** Magamel : l'application web est embarquée dans l'APK et s'ouvre sans réseau. */
public class MainActivity extends Activity {
    // adresse réservée par Google aux fichiers embarqués : rien ne sort du téléphone
    private static final String HOTE = "appassets.androidplatform.net";
    private static final String ACCUEIL = "https://" + HOTE + "/assets/index.html";
    private static final int PHOTO = 1;
    private static final int POSITION = 2;
    private static final int AVIS = 3;
    private static final String CANAL = "livraison";

    private final Handler minuteur = new Handler(Looper.getMainLooper());
    private WebView web;
    private ValueCallback<Uri[]> attente;
    private Uri photo;
    private GeolocationPermissions.Callback retourPosition;
    private String originePosition;

    @Override
    protected void onCreate(Bundle etat) {
        super.onCreate(etat);
        FrameLayout cadre = new FrameLayout(this);
        cadre.setBackgroundColor(Color.parseColor("#180B0F"));
        web = new WebView(this);
        web.setBackgroundColor(Color.parseColor("#2A0812"));
        cadre.addView(web, new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
        setContentView(cadre);

        // l'affichage évite les barres du système, l'encoche et le clavier
        if (Build.VERSION.SDK_INT >= 30) {
            cadre.setOnApplyWindowInsetsListener((v, i) -> {
                Insets m = i.getInsets(WindowInsets.Type.systemBars()
                        | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
                v.setPadding(m.left, m.top, m.right, m.bottom);
                return WindowInsets.CONSUMED;
            });
        }

        WebSettings r = web.getSettings();
        r.setJavaScriptEnabled(true);
        r.setDomStorageEnabled(true);
        r.setGeolocationEnabled(true);
        r.setMediaPlaybackRequiresUserGesture(false);
        r.setAllowFileAccess(false);
        r.setAllowContentAccess(true);
        r.setTextZoom(100);
        r.setUserAgentString(r.getUserAgentString() + " MagamelApp");
        web.setWebViewClient(new Fichiers());
        web.setWebChromeClient(new Choix());
        web.addJavascriptInterface(new Pont(), "MagamelAndroid");
        web.loadUrl(ACCUEIL);
    }

    /** Ce que la page embarquée peut demander au téléphone : écran allumé et avis de livraison. */
    private class Pont {
        @JavascriptInterface
        public void ecran(boolean allume) {
            runOnUiThread(() -> {
                if (allume) getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                else getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
            });
        }

        @JavascriptInterface
        public void autorise() {
            runOnUiThread(() -> {
                if (Build.VERSION.SDK_INT >= 33 && !avisPermis()) {
                    requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, AVIS);
                }
            });
        }

        /** Avis à l'arrivée prévue du livreur, si l'appli est passée en arrière-plan entre-temps. */
        @JavascriptInterface
        public void programme(int millis, String titre, String texte) {
            minuteur.removeCallbacksAndMessages(null);
            minuteur.postDelayed(() -> avis(titre, texte), Math.max(0, millis));
        }

        @JavascriptInterface
        public void annule() {
            minuteur.removeCallbacksAndMessages(null);
        }
    }

    private boolean avisPermis() {
        return Build.VERSION.SDK_INT < 33
                || checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED;
    }

    private void avis(String titre, String texte) {
        if (!avisPermis()) return;
        NotificationManager n = getSystemService(NotificationManager.class);
        Notification.Builder c;
        if (Build.VERSION.SDK_INT >= 26) {
            n.createNotificationChannel(new NotificationChannel(CANAL, "Livraisons", NotificationManager.IMPORTANCE_HIGH));
            c = new Notification.Builder(this, CANAL);
        } else {
            c = new Notification.Builder(this);
        }
        Intent ouvre = new Intent(this, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP);
        n.notify(1, c.setSmallIcon(android.R.drawable.ic_dialog_map).setContentTitle(titre).setContentText(texte)
                .setAutoCancel(true)
                .setContentIntent(PendingIntent.getActivity(this, 0, ouvre, PendingIntent.FLAG_IMMUTABLE))
                .build());
    }

    private class Fichiers extends WebViewClient {
        @Override
        public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest q) {
            Uri u = q.getUrl();
            if (!HOTE.equals(u.getHost())) return null;
            String chemin = u.getPath() == null ? "" : u.getPath();
            if (chemin.startsWith("/assets/")) {
                String nom = chemin.substring("/assets/".length());
                try {
                    String type = nom.endsWith(".html") ? "text/html"
                            : nom.endsWith(".png") ? "image/png"
                            : nom.endsWith(".jpg") ? "image/jpeg"
                            : nom.endsWith(".mp4") ? "video/mp4"
                            : nom.endsWith(".webmanifest") ? "application/manifest+json"
                            : "application/octet-stream";
                    return new WebResourceResponse(type, type.startsWith("text/") ? "utf-8" : null, getAssets().open(nom));
                } catch (IOException e) {
                    // fichier absent : réponse vide ci-dessous
                }
            }
            WebResourceResponse vide = new WebResourceResponse("text/plain", "utf-8", new ByteArrayInputStream(new byte[0]));
            vide.setStatusCodeAndReasonPhrase(404, "Absent");
            return vide;
        }

        @Override
        public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest q) {
            Uri u = q.getUrl();
            if (HOTE.equals(u.getHost())) return false;
            // les liens (itinéraire Google Maps, crédits) s'ouvrent dans leur application
            if ("https".equals(u.getScheme())) {
                try {
                    startActivity(new Intent(Intent.ACTION_VIEW, u));
                } catch (Exception e) {
                    // aucune application ne sait ouvrir ce lien
                }
            }
            return true;
        }
    }

    private class Choix extends WebChromeClient {
        /** Position : seule la page embarquée peut la demander, et Android pose la question à l'utilisateur. */
        @Override
        public void onGeolocationPermissionsShowPrompt(String origine, GeolocationPermissions.Callback retour) {
            if (!HOTE.equals(Uri.parse(origine).getHost())) {
                retour.invoke(origine, false, false);
                return;
            }
            if (positionPermise()) {
                retour.invoke(origine, true, false);
                return;
            }
            retourPosition = retour;
            originePosition = origine;
            requestPermissions(new String[]{Manifest.permission.ACCESS_FINE_LOCATION,
                    Manifest.permission.ACCESS_COARSE_LOCATION}, POSITION);
        }

        @Override
        public boolean onShowFileChooser(WebView v, ValueCallback<Uri[]> retour, FileChooserParams p) {
            if (attente != null) attente.onReceiveValue(null);
            attente = retour;
            photo = null;
            Intent galerie = new Intent(Intent.ACTION_GET_CONTENT);
            galerie.addCategory(Intent.CATEGORY_OPENABLE);
            galerie.setType("image/*");
            try {
                // QR code ou preuve de dépôt : l'appareil photo s'ouvre directement
                if (p.isCaptureEnabled() && Build.VERSION.SDK_INT >= 29) {
                    ContentValues c = new ContentValues();
                    c.put(MediaStore.Images.Media.DISPLAY_NAME, "magamel-" + System.currentTimeMillis() + ".jpg");
                    c.put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg");
                    photo = getContentResolver().insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, c);
                    Intent appareil = new Intent(MediaStore.ACTION_IMAGE_CAPTURE);
                    appareil.putExtra(MediaStore.EXTRA_OUTPUT, photo);
                    appareil.addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION | Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    startActivityForResult(appareil, PHOTO);
                    return true;
                }
            } catch (Exception e) {
                effacePhoto();
            }
            try {
                startActivityForResult(galerie, PHOTO);
            } catch (Exception e) {
                attente = null;
                return false;
            }
            return true;
        }
    }

    private boolean positionPermise() {
        return checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
                || checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED;
    }

    @Override
    public void onRequestPermissionsResult(int demande, String[] noms, int[] reponses) {
        super.onRequestPermissionsResult(demande, noms, reponses);
        if (demande != POSITION || retourPosition == null) return;
        retourPosition.invoke(originePosition, positionPermise(), false);
        retourPosition = null;
        originePosition = null;
    }

    private void effacePhoto() {
        if (photo != null) {
            try {
                getContentResolver().delete(photo, null, null);
            } catch (Exception e) {
                // déjà supprimée
            }
        }
        photo = null;
    }

    @Override
    protected void onActivityResult(int demande, int resultat, Intent donnees) {
        super.onActivityResult(demande, resultat, donnees);
        if (demande != PHOTO || attente == null) return;
        Uri[] choix = null;
        if (resultat == RESULT_OK) {
            if (photo != null) choix = new Uri[]{photo};
            else if (donnees != null && donnees.getData() != null) choix = new Uri[]{donnees.getData()};
        } else {
            effacePhoto();
        }
        attente.onReceiveValue(choix);
        attente = null;
        photo = null;
    }

    /** Retour : ferme la fenêtre ouverte, puis revient à l'accueil, puis quitte. */
    @Override
    public void onBackPressed() {
        web.evaluateJavascript("(()=>{const d=document.querySelector('dialog[open]');if(d){d.close();return 1}"
                + "const f=document.getElementById('fl');if(f&&!f.hidden){const b=f.querySelector('header button:last-child');if(b){b.click();return 1}}"
                + "const l=document.getElementById('v-lv');if(l&&!l.hidden){document.getElementById('t-lv').click();return 1}"
                + "const b=document.getElementById('bar');if(b&&!b.hidden){document.getElementById('back').click();return 1}"
                + "const n=document.getElementById('nav'),h=document.getElementById('t-home');if(n&&!n.hidden&&h.getAttribute('aria-current')!=='page'){h.click();return 1}"
                + "const e=document.getElementById('t-compte');if(e&&!e.hidden){document.getElementById('lg').click();return 1}"
                + "return 0})()", r -> {
            if (!"1".equals(r)) moveTaskToBack(true);
        });
    }

    @Override
    protected void onPause() {
        super.onPause();
        web.onPause();
    }

    @Override
    protected void onResume() {
        super.onResume();
        web.onResume();
    }
}
