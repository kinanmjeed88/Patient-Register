package iq.drhassan.echoreport;

import android.content.Context;
import android.print.PrintAttributes;
import android.print.PrintManager;

import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;

/**
 * Hands the app's current page to Android's print service.
 *
 * Android's WebView ignores window.print(): the host app must wire printing to
 * the platform's PrintManager itself, and that is where the printer list and
 * "Save as PDF" live. The page printed is the WebView's own document, so the
 * app's print stylesheet (the A4 sheet, chrome hidden) shapes the output
 * exactly as it does in the desktop shell.
 */
@CapacitorPlugin(name = "EchoPrint")
public class EchoPrintPlugin extends Plugin {

  @PluginMethod
  public void print(PluginCall call) {
    // The system print dialog belongs to the activity — always ask from the
    // UI thread.
    getActivity().runOnUiThread(
      () -> {
        try {
          PrintManager printer = (PrintManager) getActivity().getSystemService(Context.PRINT_SERVICE);
          if (printer == null) {
            call.reject("printing service unavailable");
            return;
          }
          String jobName = call.getString("jobName", "Echo Report");
          // The report sheet is exactly A4 with its own margins (`@page`):
          // request borderless minimums so the page is not scaled down twice.
          PrintAttributes attributes = new PrintAttributes.Builder()
            .setMediaSize(PrintAttributes.MediaSize.ISO_A4)
            .setMinMargins(PrintAttributes.Margins.NO_MARGINS)
            .build();
          printer.print(jobName, getBridge().getWebView().createPrintDocumentAdapter(jobName), attributes);
          // Resolves when the dialog opens; the system owns the job from here.
          call.resolve();
        } catch (Exception error) {
          call.reject("printing failed: " + error.getMessage(), error);
        }
      }
    );
  }
}
