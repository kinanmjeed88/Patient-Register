package iq.drhassan.echoreport;

import android.app.ActionBar;
import android.os.Bundle;

import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {

  @Override
  public void onCreate(Bundle savedInstanceState) {
    registerPlugin(EchoPrintPlugin.class);
    super.onCreate(savedInstanceState);
    // The app has exactly ONE header: the studio top bar inside the WebView
    // (brand, doctor name, search and settings buttons). The native shell
    // must never draw its own title bar above the WebView — that second bar
    // (a plain "Echo Report Studio" title line) duplicated the studio strip
    // underneath it. The committed AppTheme (res/values/styles.xml) already
    // declares no action bar; this hides it defensively in case a generated
    // Android project ever brings one back with its template theme.
    ActionBar actionBar = getActionBar();
    if (actionBar != null) {
      actionBar.hide();
    }
  }
}
