package dev.salimocasio.coqui;

import android.os.Bundle;
import android.webkit.WebView;
import androidx.activity.OnBackPressedCallback;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {

    // The page owns Back (src/native-back.ts): true when it went somewhere, false when Back should
    // leave the app, null while the page is not there to ask.
    private static final String ASK_PAGE = "window.coquiNativeBack ? window.coquiNativeBack() : null";

    @Override
    public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        getOnBackPressedDispatcher().addCallback(this, new OnBackPressedCallback(true) {
            @Override
            public void handleOnBackPressed() {
                WebView view = getBridge() == null ? null : getBridge().getWebView();
                if (view == null) {
                    leave(this);
                    return;
                }
                view.evaluateJavascript(ASK_PAGE, answer -> {
                    if ("true".equals(answer)) return;
                    if (!"false".equals(answer) && view.canGoBack()) {
                        view.goBack();
                        return;
                    }
                    leave(this);
                });
            }
        });
    }

    /** What Android does with Back when the app has no use for it. */
    private void leave(OnBackPressedCallback ours) {
        ours.setEnabled(false);
        getOnBackPressedDispatcher().onBackPressed();
        ours.setEnabled(true);
    }
}
